# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Slack OAuth connection", type: :request do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:scope) { "channels:read,chat:write,commands,users:read" }
  let(:token_response) do
    {
      ok: true,
      access_token: "xoxb-bot",
      token_type: "bot",
      scope: scope,
      bot_user_id: "B1",
      team: { id: "T1", name: "Olli HQ" },
      authed_user: { id: "U1", scope: "chat:write", access_token: "xoxp-user", token_type: "user" }
    }
  end

  before do
    allow(Rails).to receive(:cache).and_return(cache)
    stub_const("ENV", ENV.to_h.merge(
                        "FRONTEND_URL" => "https://app.test",
                        "SLACK_CLIENT_ID" => "sid", "SLACK_CLIENT_SECRET" => "ssecret",
                        "SLACK_REDIRECT_URI" => "https://api.test/v1/integrations/slack/callback"
                      ))
  end

  def sign_in_with_slack(response_body = token_response)
    stub_request(:post, "https://slack.com/api/oauth.v2.access").to_return(body: response_body.to_json)

    get "/v1/workspaces/#{workspace.slug}/integrations/slack/authorize", headers: auth_headers_for(member)
    query = Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query)

    get "/v1/integrations/slack/callback", params: { code: "c", state: query["state"] }
  end

  it "saves the connection and returns the browser as connected" do
    sign_in_with_slack

    expect(response.location).to include("platform=slack", "status=connected")
    integration = workspace.integrations.sole
    expect(integration).to have_attributes(
      platform: "slack", user: member, status: "active", access_token: "xoxb-bot",
      refresh_token: nil, token_expires_at: nil, connected_at: be_present
    )
  end

  it "keeps each granted scope whole" do
    sign_in_with_slack

    expect(workspace.integrations.sole.scopes).to eq(%w[channels:read chat:write commands users:read])
  end

  # platform_settings is plain jsonb: tokens belong only in the encrypted columns.
  it "keeps who installed the app and where, without any token" do
    sign_in_with_slack

    expect(workspace.integrations.sole.platform_settings).to eq(
      "team_id" => "T1", "team_name" => "Olli HQ", "bot_user_id" => "B1", "authed_user_id" => "U1"
    )
  end

  it "saves a rotating token with its refresh token and expiry" do
    sign_in_with_slack(token_response.merge(refresh_token: "xoxe-refresh", expires_in: 43_200))

    integration = workspace.integrations.sole
    expect(integration.refresh_token).to eq("xoxe-refresh")
    expect(integration.token_expires_at).to be_within(1.minute).of(12.hours.from_now)
  end

  it "reconnects over a disconnected row" do
    existing = create(:integration, workspace: workspace, user: member, platform: "slack", status: :inactive)

    sign_in_with_slack

    expect(workspace.integrations.sole).to have_attributes(id: existing.id, status: "active", access_token: "xoxb-bot")
  end
end
