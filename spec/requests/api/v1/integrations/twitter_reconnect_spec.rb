# frozen_string_literal: true

require "rails_helper"

RSpec.describe "An X connection that needs reconnecting", :x_on_plan do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let!(:integration) { twitter_connection(workspace, user: member, status: :error) }

  before { stub_twitter_env }

  it "keeps its account listed with the reconnect badge" do
    get "#{base}/social_accounts", headers: auth_headers_for(member)

    expect(response.parsed_body["data"].pluck("needs_reconnect")).to eq([true])
  end

  it "can be disconnected from Settings" do
    delete "#{base}/social_connections/#{integration.id}", headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
    expect(integration.reload).to be_status_inactive
  end

  it "can be disconnected through the X endpoint" do
    delete "#{base}/integrations/twitter/disconnect", headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
    expect(integration.reload).to be_status_inactive
  end

  it "is not picked over a working one when an admin disconnects" do
    integration.update!(connected_at: 1.year.ago)
    working = twitter_connection(workspace, user: member_of(workspace))

    delete "#{base}/integrations/twitter/disconnect", headers: auth_headers_for(workspace.owner)

    expect(working.reload).to be_status_inactive
    expect(integration.reload).to be_status_error
  end

  it "comes back when the same X account connects again" do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    get "#{base}/integrations/twitter/authorize", headers: auth_headers_for(member)
    state = Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query)["state"]
    stub_twitter_refresh(status: 200, body: { access_token: "new", refresh_token: "new-r", expires_in: 7200 })
    stub_request(:get, %r{api\.x\.com/2/users/me})
      .to_return(body: { data: { id: "x-#{member.id}", username: "olli", name: "Olli" } }.to_json)

    get "/v1/integrations/twitter/callback", params: { code: "c", state: state }

    expect(response.location).to include("status=connected")
    expect(integration.reload).to have_attributes(status: "active", refresh_token: "new-r")
    expect(workspace.integrations.where(platform: "twitter").count).to eq(1)
  end
end
