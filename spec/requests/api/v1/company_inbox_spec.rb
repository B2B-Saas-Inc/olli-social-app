# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Company inbox", type: :request do
  let(:workspace) { create(:workspace) }
  let(:member) { workspace.workspace_memberships.sole }
  let(:headers) { auth_headers_for(workspace.owner) }
  let(:account) { create(:social_account, workspace: workspace, user: workspace.owner, platform_name: "facebook", account_type: "organization", access_token: "fixture") }
  let(:base) { "/v1/workspaces/#{workspace.id}/inbox" }
  let(:thread) { CompanyMailbox.sole.company_conversations.create!(external_id: "t1", peer: "peer", last_activity_at: Time.current, last_inbound_at: Time.current) }
  let(:payload) { { text: "Synthetic reply", request_id: SecureRandom.uuid } }

  before do
    account.integration.update!(scopes: ["pages_messaging"])
    allow(ENV).to receive(:fetch).and_call_original
    %w[READ WRITE].each { |kind| allow(ENV).to receive(:fetch).with("COMPANY_DM_#{kind}_ACCOUNTS", "").and_return(account.id) }
    allow(FeatureFlagService).to receive(:flags_for).and_return("social_inbox" => true, "company_social_inbox" => true)
    put "#{base}/mailboxes/#{account.id}", params: { confirm_company: true, readers: [member.id], responders: [member.id] }, headers: headers, as: :json
    expect(response).to have_http_status(:no_content)
  end

  it "sends only once, then returns the reserved attempt even after a repeated submission" do
    send_dm = stub_request(:post, "#{Meta::OAuthService.graph_url}/#{account.external_id}/messages")
              .with(body: { recipient: { id: "peer" }, message: { text: "Synthetic reply" }, messaging_type: "RESPONSE" })
              .to_return(body: { recipient_id: "peer", message_id: "m1" }.to_json)
    2.times do
      post "#{base}/conversations/#{thread.id}/replies", params: payload, headers: headers, as: :json
      expect(response.parsed_body.dig("data", "outcome")).to eq("confirmed")
    end
    expect(send_dm).to have_been_requested.once
    expect(thread.company_messages.sole.encrypted_body).not_to include(payload[:text])
    post "#{base}/conversations/#{thread.id}/replies", params: payload.merge(text: "Different"), headers: headers, as: :json
    expect(response).to have_http_status(:conflict)
  end

  it "receives a Page DM, displays its history and merges the provider echo of the reply" do
    url = Meta::OAuthService.graph_url
    owner = account.external_id
    participants = { data: [{ id: owner }, { id: "customer" }] }
    stub_request(:get, "#{url}/#{owner}/conversations").with(query: hash_including("platform" => "messenger"))
      .to_return(body: { data: [{ id: "t1", updated_time: Time.current.iso8601, participants: participants }] }.to_json)
    event = { id: "in1", from: { id: "customer" }, to: { data: [{ id: owner }] }, message: "Fixture question", created_time: 1.minute.ago.iso8601 }
    history = stub_request(:get, "#{url}/t1/messages").with(query: hash_including("limit" => "50"))
    history.to_return(body: { data: [event] }.to_json)
    box = CompanyMailbox.sole
    2.times { CompanyInboxSyncJob.perform_now(box.id) }
    conversation = box.company_conversations.sole
    get "#{base}/conversations/#{conversation.id}/messages", headers: headers
    expect(response.parsed_body.fetch("data").sole.fetch("text")).to eq("Fixture question")
    expect(response.parsed_body.dig("conversation", "unread")).to be(true)

    stub_request(:post, "#{url}/#{owner}/messages").to_return(body: { recipient_id: "customer", message_id: "out1" }.to_json)
    post "#{base}/conversations/#{conversation.id}/replies", params: payload, headers: headers, as: :json
    expect(response.parsed_body.dig("data", "outcome")).to eq("confirmed")
    echo = event.merge(id: "out1", from: { id: owner }, to: { data: [{ id: "customer" }] }, message: payload[:text])
    history.to_return(body: { data: [echo, event] }.to_json)
    CompanyInboxSyncJob.perform_now(box.id)
    expect(conversation.company_messages.count).to eq(2)
    expect(conversation.company_messages.find_by!(external_id: "out1").author_id).to eq(member.user_id)
  end

  it "queues only a signed notification addressed to an opted-in Page" do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("FACEBOOK_APP_SECRET").and_return("fixture-signing-key")
    raw = { object: "page", entry: [{ id: account.external_id, messaging: [{ recipient: { id: account.external_id }, message: { mid: "m1" } }] }] }.to_json
    endpoint = "/v1/webhooks/company_inbox/meta"
    h = { "CONTENT_TYPE" => "application/json" }
    allow(CompanyInboxSyncJob).to receive(:perform_later)
    post endpoint, params: raw, headers: h
    expect(response).to have_http_status(:forbidden)
    expect(CompanyInboxSyncJob).not_to have_received(:perform_later)
    post endpoint, params: raw, headers: h.merge("X-Hub-Signature-256" => "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', 'fixture-signing-key', raw)}")
    expect(response).to have_http_status(:ok)
    expect(CompanyInboxSyncJob).to have_received(:perform_later).with(CompanyMailbox.sole.id).once
  end

  it "does not retry an ambiguous write" do
    stub_request(:post, "#{Meta::OAuthService.graph_url}/#{account.external_id}/messages").to_timeout
    post "#{base}/conversations/#{thread.id}/replies", params: payload, headers: headers, as: :json
    expect(response.parsed_body.dig("data", "outcome")).to eq("uncertain")
    post "#{base}/conversations/#{thread.id}/replies", params: payload.merge(request_id: SecureRandom.uuid), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(thread.company_messages.count).to eq(1)
  end

  it "keeps review available when the provider refuses the send permission" do
    stub_request(:post, "#{Meta::OAuthService.graph_url}/#{account.external_id}/messages").to_return(status: 403, body: "{}")
    post "#{base}/conversations/#{thread.id}/replies", params: payload, headers: headers, as: :json
    expect(response.parsed_body.dig("data", "outcome")).to eq("rejected")
    get "#{base}/conversations/#{thread.id}/messages", headers: headers
    expect(response.parsed_body.dig("conversation", "reply_block")).to eq("You have review access only.")
  end

  it "keeps read markers local and rejects a read-only send" do
    row = thread
    row.company_mailbox.update!(responders: [])
    patch "#{base}/conversations/#{row.id}/read", params: { seen_through: row.reload.last_inbound_at.iso8601(6) }, headers: headers, as: :json
    expect(response).to have_http_status(:no_content)
    expect(row.reload.read_through.keys).to eq([member.id])
    post "#{base}/conversations/#{row.id}/replies", params: payload, headers: headers, as: :json
    expect(response).to have_http_status(:forbidden)
    expect(row.company_messages).to be_empty
  end

  it "denies another teammate access to cached history, even with a valid thread ID" do
    other = create(:workspace_membership, workspace: workspace)
    get "#{base}/conversations/#{thread.id}/messages", headers: auth_headers_for(other.user)
    expect(response).to have_http_status(:forbidden)
  end

  it "purges a disconnected account and never serves its old thread" do
    row = thread
    account.integration.disconnect!
    expect(CompanyConversation.exists?(row.id)).to be(false)
    get "#{base}/conversations/#{row.id}/messages", headers: headers
    expect(response).to have_http_status(:forbidden)
  end
end
