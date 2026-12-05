# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Social OAuth connections" do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/integrations" }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  before do
    allow(Rails).to receive(:cache).and_return(cache)
    stub_const("ENV", ENV.to_h.merge(
                        "FRONTEND_URL" => "https://app.test",
                        "TWITTER_CLIENT_ID" => "tid", "TWITTER_CLIENT_SECRET" => "tsecret",
                        "TWITTER_REDIRECT_URI" => "https://api.test/v1/integrations/twitter/callback",
                        "FACEBOOK_APP_ID" => "fid", "FACEBOOK_APP_SECRET" => "fsecret",
                        "FACEBOOK_REDIRECT_URI" => "https://api.test/v1/integrations/facebook/callback",
                        "INSTAGRAM_APP_ID" => "iid", "INSTAGRAM_APP_SECRET" => "isecret",
                        "INSTAGRAM_REDIRECT_URI" => "https://api.test/v1/integrations/instagram/callback"
                      ))
  end

  def authorize_params(platform, **params)
    get "#{base}/#{platform}/authorize", params: params, headers: auth_headers_for(member)
    expect(response).to have_http_status(:ok)
    Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query)
  end

  it "connects an X company account with the PKCE verifier that matches the challenge" do
    query = authorize_params("twitter", account_type: "organization")
    sent_verifier = nil
    stub_request(:post, "https://api.x.com/2/oauth2/token").to_return do |request|
      sent_verifier = Rack::Utils.parse_query(request.body)["code_verifier"]
      { body: { access_token: "a", refresh_token: "r", expires_in: 7200, scope: "tweet.write users.read" }.to_json }
    end
    stub_request(:get, %r{api\.x\.com/2/users/me})
      .to_return(body: { data: { id: "9", username: "olli", name: "Olli" } }.to_json)

    get "/v1/integrations/twitter/callback", params: { code: "c", state: query["state"] }

    expect(Twitter::OAuthService.generate_code_challenge(sent_verifier)).to eq(query["code_challenge"])
    expect(response.location).to include("/app/#{workspace.slug}/settings", "status=connected")
    expect(SocialAccount.last).to have_attributes(platform: "twitter", account_type: "organization", handle: "olli")
  end

  it "asks Facebook for permissions by name unless a login configuration is set" do
    expect(authorize_params("facebook")).to include("scope" => "pages_show_list,pages_read_engagement,pages_manage_posts")

    ENV["FACEBOOK_LOGIN_CONFIG_ID"] = "cfg-1"
    query = authorize_params("facebook")

    expect(query).to include("config_id" => "cfg-1", "response_type" => "code")
    expect(query).not_to have_key("scope")
  end

  it "connects every Facebook Page the person can post to" do
    query = authorize_params("facebook")
    stub_request(:get, %r{graph\.facebook\.com/v27\.0/oauth/access_token})
      .to_return(body: { access_token: "u", expires_in: 5000 }.to_json)
    stub_request(:get, %r{graph\.facebook\.com/v27\.0/me\?}).to_return(body: { id: "1", name: "Pat" }.to_json)
    stub_request(:get, %r{graph\.facebook\.com/v27\.0/me/accounts}).to_return(
      body: { data: [{ id: "10", name: "Page A", access_token: "pa", tasks: ["CREATE_CONTENT"] },
                     { id: "11", name: "Read only", access_token: "pb", tasks: ["ANALYZE"] }] }.to_json
    )

    get "/v1/integrations/facebook/callback", params: { code: "c", state: query["state"] }

    expect(SocialAccount.pluck(:name, :account_type)).to eq([["Page A", "organization"]])
    expect(SocialAccount.last.publishing_token).to eq("pa")
  end

  it "connects an Instagram creator as a personal account" do
    query = authorize_params("instagram")
    stub_request(:post, "https://api.instagram.com/oauth/access_token")
      .to_return(body: { data: [{ access_token: "s", user_id: "5" }] }.to_json)
    stub_request(:get, %r{graph\.instagram\.com/access_token}).to_return(body: { access_token: "l", expires_in: 5_000_000 }.to_json)
    stub_request(:get, %r{graph\.instagram\.com/v27\.0/me})
      .to_return(body: { user_id: "5", username: "pat", account_type: "MEDIA_CREATOR" }.to_json)

    get "/v1/integrations/instagram/callback", params: { code: "c", state: query["state"] }

    expect(SocialAccount.last).to have_attributes(platform: "instagram", account_type: "personal", handle: "pat")
  end

  it "sends failures back to Settings without the app secret" do
    query = authorize_params("facebook")
    stub_request(:get, /graph\.facebook\.com/).to_return(status: 400, body: { error: { message: "Bad code" } }.to_json)

    get "/v1/integrations/facebook/callback", params: { code: "c", state: query["state"] }

    expect(response.location).to include("status=error", "Bad+code")
    expect(response.location).not_to include("fsecret")
  end

  it "rejects a replayed or forged state" do
    get "/v1/integrations/facebook/callback", params: { code: "c", state: "forged" }

    expect(response.location).to include("status=error")
    expect(SocialAccount.count).to eq(0)
  end

  it "says when a network is not set up" do
    stub_const("ENV", ENV.to_h.except("INSTAGRAM_APP_ID"))

    get "#{base}/instagram/authorize", headers: auth_headers_for(member)

    expect(response.parsed_body.dig("error", "code")).to eq("PLATFORM_NOT_CONFIGURED")
  end
end
