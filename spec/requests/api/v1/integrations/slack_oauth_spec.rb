# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Slack connection", type: :request do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/integrations" }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:grant) do
    { ok: true, access_token: "xoxb-bot", scope: "channels:read,chat:write", bot_user_id: "UBOT",
      team: { id: "T1", name: "Acme" }, authed_user: { id: "U7", access_token: "xoxp-user" } }
  end

  before do
    allow(Rails).to receive(:cache).and_return(cache)
    stub_const("ENV", ENV.to_h.merge(
                        "FRONTEND_URL" => "https://app.test",
                        "SLACK_CLIENT_ID" => "sid", "SLACK_CLIENT_SECRET" => "ssecret",
                        "SLACK_REDIRECT_URI" => "https://api.test/v1/integrations/slack/callback"
                      ))
  end

  def start_sign_in
    get "#{base}/slack/authorize", headers: auth_headers_for(member)
    Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query).fetch("state")
  end

  def stub_exchange(body = grant)
    stub_request(:post, "https://slack.com/api/oauth.v2.access").to_return(body: body.to_json)
  end

  def finish_sign_in(**params)
    get "/v1/integrations/slack/callback", params: { code: "c", state: start_sign_in }.merge(params)
  end

  def settings_url
    "https://app.test/app/#{workspace.slug}/settings"
  end

  def redirect_query
    Rack::Utils.parse_query(URI(response.location).query)
  end

  # Notification DMs find the member by email, then open a DM with them.
  it "asks for the scopes a notification DM needs" do
    get "#{base}/slack/authorize", headers: auth_headers_for(member)

    query = Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query)
    scopes = query.fetch("scope").split(",")
    expect(scopes).to include("users:read", "users:read.email", "im:write", "chat:write")
    manifest = JSON.parse(Rails.root.join("slack/manifest.json").read)
    expect(scopes).to match_array(manifest.fetch("oauth_config").fetch("scopes").fetch("bot"))
    expect(query).not_to have_key("user_scope")
  end

  it "saves the connection and returns to the workspace's settings" do
    stub_exchange

    finish_sign_in

    expect(response.location).to start_with("#{settings_url}?")
    expect(redirect_query).to eq("tab" => "integrations", "platform" => "slack", "status" => "connected")
    expect(workspace.integrations.sole).to have_attributes(
      platform: "slack", user: member, status: "active", access_token: "xoxb-bot",
      scopes: ["channels:read", "chat:write"],
      platform_settings: { "team_id" => "T1", "team_name" => "Acme", "bot_user_id" => "UBOT",
                           "authed_user_id" => "U7" }
    )
  end

  it "keeps tokens out of the unencrypted settings and out of the integrations list" do
    stub_exchange
    finish_sign_in

    get base, headers: auth_headers_for(member)

    expect(workspace.integrations.sole.platform_settings.to_json).not_to include("xox")
    expect(response.body).to include("Acme")
    expect(response.body).not_to include("xox")
  end

  it "lists channels with the saved bot token" do
    stub_exchange
    finish_sign_in
    channels = stub_request(:get, %r{slack\.com/api/conversations\.list})
               .with(headers: { "Authorization" => "Bearer xoxb-bot" })
               .to_return(body: { ok: true, channels: [{ id: "C1", name: "general" }] }.to_json)

    get "#{base}/slack/channels", headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
    expect(channels).to have_been_requested
  end

  it "updates the same connection when the member reconnects" do
    stub_exchange
    finish_sign_in
    stub_exchange(grant.merge(access_token: "xoxb-second"))

    finish_sign_in

    expect(workspace.integrations.sole.access_token).to eq("xoxb-second")
  end

  it "shows Slack's reason when it refuses the code" do
    stub_exchange(ok: false, error: "invalid_code")

    finish_sign_in

    expect(response.location).to start_with("#{settings_url}?")
    expect(redirect_query).to include("status" => "error", "message" => "Slack OAuth error: invalid_code")
    expect(workspace.integrations).to be_empty
  end

  it "reports a cancelled sign-in without exchanging a code" do
    exchange = stub_exchange

    finish_sign_in(code: nil, error: "access_denied")

    expect(response.location).to start_with("#{settings_url}?")
    expect(redirect_query).to include("status" => "error", "message" => "The connection was cancelled.")
    expect(exchange).not_to have_been_requested
  end

  it "sends an expired or forged state back to Settings" do
    get "/v1/integrations/slack/callback", params: { code: "c", state: "forged" }

    expect(response.location).to start_with("https://app.test/settings?")
    expect(redirect_query).to include("platform" => "slack", "status" => "error")
  end
end
