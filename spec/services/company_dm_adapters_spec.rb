# frozen_string_literal: true

require "rails_helper"

RSpec.describe CompanyInbox do
  it "reads X two-person events belonging to the selected owner, never groups or other identities" do
    client = instance_double(Twitter::ApiClient)
    allow(Twitter::ApiClient).to receive(:new).and_return(client)
    box = CompanyMailbox.new(external_id: "22", social_account: SocialAccount.new)
    adapter = CompanyInbox::X.new(box)
    events = %w[11-22 11-33 12345].map do |id|
      { "event_type" => "MessageCreate", "dm_conversation_id" => id, "id" => id,
        "sender_id" => "11", "text" => "Fixture", "created_at" => Time.current.iso8601 }
    end
    allow(client).to receive(:get).with("dm_events", params: hash_including(pagination_token: "next"))
                                  .and_return("data" => events)
    rows, checkpoint = adapter.page("after" => "next")
    expect(rows.sole).to include(thread: "11-22", peer: "11", direction: "inbound")
    expect(checkpoint).to eq({})
    allow(client).to receive(:post).with("dm_conversations/11-22/messages", body: { text: "Reply" })
                                    .and_return("data" => { "dm_event_id" => "42", "dm_conversation_id" => "11-33" })
    expect(adapter.send_reply(CompanyConversation.new(external_id: "11-22"), "Reply")).to be_nil
    expect(client).to have_received(:post).once
  end

  it "scopes Instagram history to the selected two-person inbox conversation" do
    integration = Integration.new(access_token: "fixture-token")
    account = SocialAccount.new(integration: integration)
    adapter = CompanyInbox::MetaGraph.new(CompanyMailbox.new(platform: "instagram", external_id: "brand", social_account: account))
    route = stub_request(:get, "#{Meta::OAuthService.graph_url}/brand/conversations")
            .with(query: hash_including("folder" => "inbox", "platform" => "instagram"))
    item = { id: "t1", updated_time: Time.current.iso8601 }
    route.to_return(body: { data: [item.merge(participants: { data: %w[brand buyer extra].map { |id| { id: id } } })] }.to_json)
    expect(adapter.page({})).to eq([[], {}])
    route.to_return(body: { data: [item.merge(participants: { data: %w[brand buyer].map { |id| { id: id } } })] }.to_json)
    rows = %w[buyer other].map do |id|
      { id: "m-#{id}", from: { id: id }, to: { data: [{ id: "brand" }] }, message: "Private", created_time: Time.current.iso8601 }
    end
    stub_request(:get, "#{Meta::OAuthService.graph_url}/t1/messages")
      .with(query: hash_including("limit" => "50"))
      .to_return(body: { data: rows }.to_json)
    expect(adapter.page({}).first.sole).to include(peer: "buyer", direction: "inbound")
  end
end
