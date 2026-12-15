# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Social OAuth connections", :x_on_plan do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/integrations" }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  before do
    stub_request(:get, %r{graph\.facebook\.com/v27\.0/me/permissions})
      .to_return(body: { data: [{ permission: "instagram_basic", status: "granted" },
                                { permission: "instagram_content_publish", status: "granted" },
                                { permission: "instagram_manage_comments", status: "declined" }] }.to_json)
    allow(Rails).to receive(:cache).and_return(cache)
    stub_const("ENV", ENV.to_h.merge(
                        "FRONTEND_URL" => "https://app.test",
                        "TWITTER_CLIENT_ID" => "tid", "TWITTER_CLIENT_SECRET" => "tsecret",
                        "TWITTER_REDIRECT_URI" => "https://api.test/v1/integrations/twitter/callback",
                        "FACEBOOK_APP_ID" => "fid", "FACEBOOK_APP_SECRET" => "fsecret",
                        "FACEBOOK_REDIRECT_URI" => "https://api.test/v1/integrations/facebook/callback",
                        "INSTAGRAM_LOGIN_CONFIG_ID" => "ig-cfg",
                        "INSTAGRAM_REDIRECT_URI" => "https://api.test/v1/integrations/instagram/callback"
                      ))
  end

  # Meta's answers to an Instagram sign-in that shared the given accounts.
  def stub_instagram_sign_in(*usernames, business_id: "biz-1", expires_in: nil)
    stub_request(:get, %r{graph\.facebook\.com/v27\.0/oauth/access_token})
      .to_return(body: { access_token: "business-token", expires_in: expires_in }.compact.to_json)
    stub_request(:get, %r{graph\.facebook\.com/v27\.0/me\?})
      .to_return(body: { id: "system-user", client_business_id: business_id }.compact.to_json)
    accounts = usernames.map { |username| { id: "ig-#{username}", username: username } }
    stub_request(:get, %r{graph\.facebook\.com/v27\.0/me/assigned_instagram_accounts})
      .to_return(body: { data: accounts }.to_json)
    accounts.each do |account|
      stub_request(:get, %r{graph\.facebook\.com/v27\.0/#{account[:id]}\?})
        .to_return(body: account.merge(name: account[:username].capitalize).to_json)
    end
  end

  def stub_bluesky_metadata(issuer)
    stub_request(:get, "#{issuer}/.well-known/oauth-authorization-server").to_return(body: {
      issuer: issuer, authorization_endpoint: "#{issuer}/oauth/authorize", token_endpoint: "#{issuer}/oauth/token",
      pushed_authorization_request_endpoint: "#{issuer}/oauth/par"
    }.to_json)
  end

  def stub_bluesky_token(issuer, did, pds, key, par)
    stub_request(:post, "#{issuer}/oauth/token").with do |request|
      params = Rack::Utils.parse_query(request.body)
      JWT.decode(request.headers.fetch("Dpop"), nil, false).last.fetch("jwk") == key &&
        Bluesky::OAuthService.digest(params.fetch("code_verifier")) == par.fetch("code_challenge")
    end.to_return(body: { sub: did, token_type: "DPoP", scope: Bluesky::OAuthService::SCOPE, access_token: "a", refresh_token: "r",
                          expires_in: 3600 }.to_json)
    service = { id: "#atproto_pds", type: "AtprotoPersonalDataServer", serviceEndpoint: pds }
    document = { id: did, alsoKnownAs: ["at://fixture.bsky.social"], service: [service] }
    stub_request(:get, "https://plc.directory/#{did}").to_return(body: document.to_json)
    stub_request(:get, "#{pds}/.well-known/oauth-protected-resource").to_return(body: { resource: pds, authorization_servers: [issuer] }.to_json)
  end

  def sign_in_to_instagram(**params)
    query = authorize_params("instagram", **params)
    get "/v1/integrations/instagram/callback", params: { code: "c", state: query["state"] }
  end

  def authorize_params(platform, **params)
    get "#{base}/#{platform}/authorize", params: params, headers: auth_headers_for(member)
    expect(response).to have_http_status(:ok)
    Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query)
  end

  it "binds a Google grant to the YouTube channel the user picked, not the Google identity" do
    ENV.merge!("YOUTUBE_CLIENT_ID" => "client", "YOUTUBE_CLIENT_SECRET" => "fixture", "YOUTUBE_REDIRECT_URI" => "https://api.test/v1/integrations/youtube/callback")
    query = authorize_params("youtube")
    expect(query.fetch("scope").split).to match_array(Youtube::OAuthService::SCOPES)
    stub_request(:post, Youtube::OAuthService::TOKEN)
      .to_return(body: { access_token: "a", refresh_token: "r", scope: query["scope"], expires_in: 3600 }.to_json)
    stub_request(:get, "#{Youtube::OAuthService::API}/channels").with(query: { mine: "true", part: "snippet" })
                                                                .to_return(body: '{"items":[{"id":"channel","snippet":{"title":"Test Channel"}}]}')
    get "/v1/integrations/youtube/callback", params: { state: query.fetch("state"), code: "code" }
    expect(response.location).to include("status=connected")
    expect(SocialAccount.last).to have_attributes(external_id: "channel", name: "Test Channel", user: member)
  end

  it "connects whichever Threads profile the user signs in with, with no operator allowlist" do
    ENV.merge!("THREADS_APP_ID" => "tid", "THREADS_APP_SECRET" => "fixture", "THREADS_REDIRECT_URI" => "https://api.test/v1/integrations/threads/callback")
    ENV.delete("THREADS_PUBLISH_ACCOUNTS")
    query = authorize_params("threads")
    expect(query.fetch("scope").split(",")).to match_array(Threads::OAuthService::SCOPES)
    allow(Threads::OAuthService).to receive(:exchange).with("code").and_return([{ "id" => "42", "username" => "someone" }, "t", 1.day.from_now])
    get "/v1/integrations/threads/callback", params: { state: query.fetch("state"), code: "code" }
    expect(response.location).to include("status=connected")
    expect(SocialAccount.last).to have_attributes(platform: "threads", external_id: "42", handle: "someone", user: member)
  end

  it "completes Bluesky PAR with the same proof key and PKCE verifier and binds the issuer to the DID" do
    issuer = Bluesky::OAuthService::ISSUER
    did = "did:plc:#{"a" * 24}"
    pds = "https://fixture.us-east.host.bsky.network"
    ENV.merge!("BLUESKY_CLIENT_ID" => "https://api.test/v1/integrations/bluesky/client-metadata",
               "BLUESKY_REDIRECT_URI" => "https://api.test/v1/integrations/bluesky/callback")
    get "/v1/integrations/bluesky/client-metadata"
    expect(response.parsed_body).to include("dpop_bound_access_tokens" => true)
    stub_bluesky_metadata(issuer)
    par = key = nil
    stub_request(:post, "#{issuer}/oauth/par").to_return do |request|
      par = Rack::Utils.parse_query(request.body)
      key = JWT.decode(request.headers.fetch("Dpop"), nil, false).last.fetch("jwk")
      { body: '{"request_uri":"urn:test"}' }
    end
    expect(authorize_params("bluesky")).to include("request_uri" => "urn:test")
    expect(key).not_to have_key("d")
    stub_bluesky_token(issuer, did, pds, key, par)
    get "/v1/integrations/bluesky/callback", params: { state: par.fetch("state"), code: "c", iss: issuer }
    expect(response.location).to include("status=connected")
    expect(SocialAccount.last).to have_attributes(external_id: did, handle: "fixture.bsky.social", user: member)
  end

  it "connects an X company account with the PKCE verifier that matches the challenge" do
    query = authorize_params("twitter", account_type: "organization")
    expect(query.fetch("scope").split).not_to include("dm.read", "dm.write")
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

  it "limits YouTube reply consent to the approved owner and rejects a different channel" do
    ENV.merge!("YOUTUBE_CLIENT_ID" => "client", "YOUTUBE_CLIENT_SECRET" => "fixture",
               "YOUTUBE_REDIRECT_URI" => "https://api.test/v1/integrations/youtube/callback")
    account = create(:social_account, workspace: workspace, user: workspace.owner, platform_name: "youtube", account_type: "organization")
    allow(FeatureFlagService).to receive(:flags_for).and_return("social_inbox" => true, "company_social_inbox" => true)
    ENV["COMPANY_DM_READ_ACCOUNTS"] = account.id
    ENV["COMPANY_DM_WRITE_ACCOUNTS"] = account.id
    get "#{base}/youtube/authorize", params: { mailbox_account_id: account.id }, headers: auth_headers_for(member)
    expect(response).to have_http_status(:forbidden)
    get "#{base}/youtube/authorize", params: { mailbox_account_id: account.id }, headers: auth_headers_for(workspace.owner)
    query = Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query)
    expect(query.fetch("scope").split).to include("https://www.googleapis.com/auth/youtube.force-ssl")
    tokens = { "scope" => query["scope"], "access_token" => "fixture" }
    allow(Youtube::OAuthService).to receive_messages(tokens: tokens, channel: { "id" => "different" })
    get "/v1/integrations/youtube/callback", params: { code: "c", state: query["state"] }
    expect(response.location).to include("status=error")
    expect(account.reload.account_type).to eq("organization")
  end

  it "requests X messaging scopes only for the approved admin-owned mailbox and refuses a different identity" do
    owner = workspace.owner
    account = create(:social_account, workspace: workspace, user: owner, platform_name: "twitter", account_type: "organization")
    allow(FeatureFlagService).to receive(:flags_for).and_return("social_inbox" => true, "company_social_inbox" => true)
    ENV["COMPANY_DM_READ_ACCOUNTS"] = account.id
    get "#{base}/twitter/authorize", params: { mailbox_account_id: account.id }, headers: auth_headers_for(owner)
    expect(response).to have_http_status(:ok)
    query = Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query)
    expect(query.fetch("scope").split).to include("dm.read")
    expect(query.fetch("scope").split).not_to include("dm.write")
    stub_request(:post, "https://api.x.com/2/oauth2/token").to_return(body: { access_token: "fixture", expires_in: 7200 }.to_json)
    stub_request(:get, %r{api\.x\.com/2/users/me}).to_return(body: { data: { id: "other", username: "other" } }.to_json)
    expect do
      get "/v1/integrations/twitter/callback", params: { code: "c", state: query["state"] }
    end.not_to change(SocialAccount, :count)
    expect(response.location).to include("status=error")
  end

  it "asks Facebook for permissions by name unless a login configuration is set" do
    expect(authorize_params("facebook")).to include("scope" => Meta::OAuthService::SCOPES.join(","))
    expect(Meta::OAuthService::SCOPES).to include("pages_read_user_content")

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

  it "signs in to Instagram through the saved login configuration" do
    query = authorize_params("instagram")

    expect(query).to include("client_id" => "fid", "config_id" => "ig-cfg", "response_type" => "code",
                             "redirect_uri" => "https://api.test/v1/integrations/instagram/callback")
    expect(query).not_to have_key("scope")
  end

  it "connects a shared Instagram account as a personal one unless told otherwise" do
    stub_instagram_sign_in("pat")

    sign_in_to_instagram

    expect(response.location).to include("status=connected")
    expect(SocialAccount.last).to have_attributes(platform: "instagram", account_type: "personal",
                                                  external_id: "ig-pat", handle: "pat", name: "Pat")
    expect(SocialAccount.last.publishing_token).to eq("business-token")
    expect(Integration.last).to have_attributes(
      token_expires_at: nil, scopes: %w[instagram_basic instagram_content_publish],
      platform_settings: { "client_business_id" => "biz-1", "username" => "pat" }
    )
  end

  it "keeps one connection per business portfolio and retires accounts no longer shared" do
    stub_instagram_sign_in("brand", "shop")
    sign_in_to_instagram(account_type: "organization")
    stub_instagram_sign_in("brand", expires_in: 5_184_000)
    sign_in_to_instagram(account_type: "organization")

    expect(Integration.where(platform: "instagram").count).to eq(1)
    expect(Integration.last.token_expires_at).to be_within(1.minute).of(60.days.from_now)
    expect(SocialAccount.order(:handle).pluck(:handle, :account_type, :status))
      .to eq([%w[brand organization active], %w[shop organization inactive]])
  end

  it "holds a second connection for a second business portfolio" do
    stub_instagram_sign_in("brand")
    sign_in_to_instagram
    stub_instagram_sign_in("other", business_id: "biz-2")
    sign_in_to_instagram

    expect(Integration.where(platform: "instagram").count).to eq(2)
    expect(SocialAccount.status_active.pluck(:handle)).to contain_exactly("brand", "other")
  end

  it "connects an account whose profile lookup fails" do
    stub_instagram_sign_in("pat")
    stub_request(:get, %r{graph\.facebook\.com/v27\.0/ig-pat\?}).to_return(status: 500, body: "oops")

    sign_in_to_instagram

    expect(SocialAccount.last).to have_attributes(name: "pat", handle: "pat")
  end

  it "says when no Instagram account was shared" do
    stub_instagram_sign_in

    sign_in_to_instagram

    expect(response.location).to include("status=error", "No+Instagram+account+was+shared")
    expect(Integration.count).to eq(0)
  end

  it "says when the login configuration issues the wrong kind of token" do
    stub_instagram_sign_in("pat", business_id: nil)

    sign_in_to_instagram

    expect(response.location).to include("status=error", "business+integration+system+user")
    expect(response.location).not_to include("fsecret", "business-token")
    expect(Integration.count).to eq(0)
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
    stub_const("ENV", ENV.to_h.except("INSTAGRAM_LOGIN_CONFIG_ID"))

    get "#{base}/instagram/authorize", headers: auth_headers_for(member)

    expect(response.parsed_body.dig("error", "code")).to eq("PLATFORM_NOT_CONFIGURED")
  end
end
