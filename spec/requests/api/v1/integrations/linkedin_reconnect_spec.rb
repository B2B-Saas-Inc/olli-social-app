# frozen_string_literal: true

require "rails_helper"

RSpec.describe "A LinkedIn connection that needs reconnecting" do
  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let!(:integration) { with_company_page(linkedin_connection(workspace, user: member)) }

  before do
    stub_linkedin_env
    fresh_linkedin_breaker
  end

  def refused
    integration.tap { |connection| connection.update!(status: :error) }
  end

  it "keeps its accounts listed with the reconnect badge" do
    refused

    get "#{base}/social_accounts", headers: auth_headers_for(member)

    expect(response.parsed_body["data"].pluck("needs_reconnect")).to eq([true, true])
  end

  it "can be disconnected from Settings" do
    delete "#{base}/social_connections/#{refused.id}", headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
    expect(integration.reload).to be_status_inactive
    expect(integration.social_accounts.map(&:status).uniq).to eq(["inactive"])
  end

  it "can be disconnected through the LinkedIn endpoint" do
    refused

    delete "#{base}/integrations/linkedin/disconnect", headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
    expect(integration.reload).to be_status_inactive
  end

  it "does not let another member disconnect it" do
    delete "#{base}/social_connections/#{refused.id}", headers: auth_headers_for(member_of(workspace))

    expect(response).to have_http_status(:forbidden)
    expect(integration.reload).to be_status_error
  end

  it "is not picked over a working one when an admin disconnects" do
    refused.update!(connected_at: 1.year.ago)
    working = linkedin_connection(workspace, user: member_of(workspace))

    delete "#{base}/integrations/linkedin/disconnect", headers: auth_headers_for(admin)

    expect(working.reload).to be_status_inactive
    expect(integration.reload).to be_status_error
  end

  it "asks for a reconnect instead of refreshing company pages" do
    post "#{base}/social_connections/#{refused.id}/refresh", headers: auth_headers_for(member)

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.dig("error", "message")).to eq("Reconnect this account to refresh it.")
  end

  ["integrations/linkedin/organizations", "integrations/linkedin/mentions"].each do |path|
    it "answers #{path} with reconnect_required when LinkedIn turns the connection away" do
      stub_linkedin_refresh

      get "#{base}/#{path}", params: { organization_id: "123" }, headers: auth_headers_for(member)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("RECONNECT_REQUIRED")
      expect(integration.reload).to be_status_error
    end
  end

  it "answers a company page refresh the same way" do
    stub_linkedin_refresh

    post "#{base}/social_connections/#{integration.id}/refresh", headers: auth_headers_for(member)

    expect(response.parsed_body.dig("error", "code")).to eq("RECONNECT_REQUIRED")
  end

  it "fails a due post with a request to reconnect" do
    refused
    event = create(:calendar_event, workspace: workspace, user: member, platform: "linkedin",
                                    social_account: integration.social_accounts.first,
                                    status: :publishing, scheduled_for: 1.minute.ago, content: "Hello")

    Social::Publisher.new(event).call

    expect(event.reload).to have_attributes(status: "failed")
    expect(event.publish_error).to include("is disconnected. Reconnect it")
  end

  it "tells the author to reconnect when publishing is what finds out" do
    stub_linkedin_refresh
    event = create(:calendar_event, workspace: workspace, user: member, platform: "linkedin",
                                    social_account: integration.social_accounts.first,
                                    status: :publishing, scheduled_for: 1.minute.ago, content: "Hello")

    Social::Publisher.new(event).call

    expect(event.reload.publish_error).to eq(Linkedin::ReconnectRequiredError.new.message)
    expect(Notification.where(user: member).pluck(:notification_type))
      .to contain_exactly("system_announcement", "content_failed")
  end

  it "comes back, with its company page, when the same member connects again" do
    refused
    cache = ActiveSupport::Cache::MemoryStore.new
    allow(Rails).to receive(:cache).and_return(cache)
    get "#{base}/integrations/linkedin/authorize", headers: auth_headers_for(member)
    state = Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query)["state"]
    stub_linkedin_refresh(status: 200, body: { access_token: "new", refresh_token: "new-r", expires_in: 5_184_000 })
    stub_request(:get, %r{api\.linkedin\.com/v2/me})
      .to_return(body: { id: "member-#{member.id}" }.to_json)
    stub_request(:get, %r{api\.linkedin\.com/rest/organizationAcls}).to_return(body: { elements: [] }.to_json)

    get "/v1/integrations/linkedin/callback", params: { code: "c", state: state }

    expect(response.location).to include("status=connected")
    expect(integration.reload).to be_status_active
    expect(integration.platform_settings["selected_organization_id"]).to eq("123")
    expect(integration.social_accounts.status_active.count).to eq(2)
  end

  describe "found by a background job" do
    before { stub_linkedin_refresh }

    it "stops the sync, tells the owner and admin once, and leaves it out of later runs", :aggregate_failures do
      create(:calendar_event, workspace: workspace, user: member, platform: "linkedin",
                              status: :published, linkedin_post_id: "urn:li:share:1")
      allow(Linkedin::PostService).to receive(:new).and_call_original

      expect { LinkedinSyncJob.perform_now(workspace.id) }
        .to have_enqueued_mail(ConnectionMailer, :linkedin_reconnect).twice

      expect(integration.reload).to be_status_error
      # One for each import stage, none for post metrics.
      expect(Linkedin::PostService).to have_received(:new).twice
      expect(a_request(:post, LinkedinHelpers::LINKEDIN_TOKEN_URL)).to have_been_made.once
      expect(a_request(:any, /api\.linkedin\.com/)).not_to have_been_made
      expect { Recurring::LinkedinSyncAllJob.perform_now }.not_to have_enqueued_job(LinkedinSyncJob)
    end

    it "is also found by the daily follower snapshot, which covers every connection" do
      other = linkedin_connection(workspace, user: member_of(workspace))

      2.times { FollowerSnapshotJob.perform_now }

      expect([integration.reload, other.reload]).to all(be_status_error)
      expect(Notification.where(title: Linkedin::ReconnectNotice::TITLE, user: other.user).count).to eq(1)
    end
  end
end
