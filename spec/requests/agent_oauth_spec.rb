# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Agent OAuth", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:redirect_uri) { "https://claude.ai/api/mcp/auth_callback" }
  let(:verifier) { SecureRandom.urlsafe_base64(48) }
  let(:challenge) { Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false) }

  def register(uris = [redirect_uri], name: "Claude")
    post "/oauth/register", params: { client_name: name, redirect_uris: uris }, as: :json
    response.parsed_body
  end

  def consent(client_id, approve: true, headers: auth_headers_for(user), **overrides)
    post "/v1/oauth/authorization", headers: headers, as: :json, params: {
      client_id: client_id, redirect_uri: redirect_uri, code_challenge: challenge,
      code_challenge_method: "S256", state: "xyz", approve: approve
    }.merge(overrides)
  end

  def code_from_consent(client_id)
    consent(client_id)
    Rack::Utils.parse_query(URI.parse(response.parsed_body.dig("data", "redirect_to")).query).fetch("code")
  end

  def exchange(client_id, code, with: verifier)
    post "/oauth/token", params: {
      grant_type: "authorization_code", client_id: client_id, code: code,
      redirect_uri: redirect_uri, code_verifier: with
    }
    response.parsed_body
  end

  def connect
    client_id = register.fetch("client_id")
    [client_id, exchange(client_id, code_from_consent(client_id))]
  end

  describe "discovery and registration" do
    it "publishes metadata that requires PKCE S256" do
      get "/.well-known/oauth-authorization-server"
      body = response.parsed_body
      expect(response).to have_http_status(:ok)
      expect(body["code_challenge_methods_supported"]).to eq(%w[S256])
      expect(body["token_endpoint"]).to end_with("/oauth/token")
      expect(body["authorization_endpoint"]).to end_with("/oauth/authorize")
    end

    it "registers a public client" do
      body = register
      expect(response).to have_http_status(:created)
      expect(body["token_endpoint_auth_method"]).to eq("none")
      expect(body).not_to have_key("client_secret")
    end

    it "refuses redirect addresses that are not https or loopback" do
      ["http://evil.example/cb", "javascript:alert(1)", "https://ok.example/cb#frag", "myapp://cb"].each do |uri|
        register([uri])
        expect(response).to have_http_status(:bad_request), uri
        expect(response.parsed_body["error"]).to eq("invalid_client_metadata")
      end
    end

    it "accepts a loopback redirect on any port" do
      client = AgentOAuthClient.create!(name: "Claude Code", redirect_uris: ["http://localhost/callback"])
      expect(client.redirect_uri_registered?("http://localhost:53124/callback")).to be(true)
      expect(client.redirect_uri_registered?("http://localhost:53124/other")).to be(false)
      expect(client.redirect_uri_registered?("http://evil.example:53124/callback")).to be(false)
    end
  end

  describe "consent" do
    let(:client_id) { register.fetch("client_id") }

    it "describes the request to the signed-in person" do
      get "/v1/oauth/authorization", headers: auth_headers_for(user), params: {
        client_id: client_id, redirect_uri: redirect_uri, code_challenge: challenge, code_challenge_method: "S256"
      }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"]).to include("client_name" => "Claude", "redirect_host" => "claude.ai")
    end

    it "requires sign-in" do
      consent(client_id, headers: {})
      expect(response).to have_http_status(:unauthorized)
    end

    it "does not redirect to an unregistered address" do
      consent(client_id, redirect_uri: "https://evil.example/cb")
      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body.to_s).not_to include("redirect_to")
    end

    it "requires an S256 challenge" do
      consent(client_id, code_challenge_method: "plain")
      expect(response).to have_http_status(:bad_request)
    end

    it "returns a code with the state and issuer" do
      consent(client_id)
      query = Rack::Utils.parse_query(URI.parse(response.parsed_body.dig("data", "redirect_to")).query)
      expect(query).to include("state" => "xyz", "iss" => "http://www.example.com")
      expect(query["code"]).to be_present
    end

    it "reports a refusal without a code" do
      consent(client_id, approve: false)
      query = Rack::Utils.parse_query(URI.parse(response.parsed_body.dig("data", "redirect_to")).query)
      expect(query).to include("error" => "access_denied", "state" => "xyz")
      expect(query).not_to have_key("code")
    end

    it "cannot be given by an API key or an agent token" do
      key = ApiKey.generate_for(user, name: "k").fetch(:token)
      consent(client_id, headers: { "Authorization" => "Bearer #{key}" })
      expect(response).to have_http_status(:forbidden)

      _, tokens = connect
      consent(client_id, headers: { "Authorization" => "Bearer #{tokens["access_token"]}" })
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "tokens" do
    it "exchanges a code once, and ends the connection if it is replayed" do
      client_id = register.fetch("client_id")
      code = code_from_consent(client_id)
      tokens = exchange(client_id, code)
      expect(response).to have_http_status(:ok)
      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(tokens["access_token"]).to start_with("olli_at_")

      expect(exchange(client_id, code)["error"]).to eq("invalid_grant")
      get "/v1/profile", headers: { "Authorization" => "Bearer #{tokens["access_token"]}" }
      expect(response).to have_http_status(:unauthorized)
    end

    it "refuses a wrong verifier, another client and an expired code" do
      client_id = register.fetch("client_id")
      expect(exchange(client_id, code_from_consent(client_id), with: SecureRandom.urlsafe_base64(48))["error"]).to eq("invalid_grant")

      other = register(name: "Other").fetch("client_id")
      expect(exchange(other, code_from_consent(client_id))["error"]).to eq("invalid_grant")

      code = code_from_consent(client_id)
      travel_to(6.minutes.from_now) { expect(exchange(client_id, code)["error"]).to eq("invalid_grant") }
    end

    it "stores no token or code in the clear" do
      client_id, tokens = connect
      stored = AgentOAuthToken.last.attributes.values.map(&:to_s) + AgentOAuthCode.last.attributes.values.map(&:to_s)
      expect(stored).not_to include(tokens["access_token"], tokens["refresh_token"])
      expect(client_id).to be_present
    end

    it "acts as the person until the access token expires" do
      _, tokens = connect
      headers = { "Authorization" => "Bearer #{tokens["access_token"]}" }
      get "/v1/profile", headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "id")).to eq(user.id)

      travel_to(61.minutes.from_now) do
        get "/v1/profile", headers: headers
        expect(response).to have_http_status(:unauthorized)
      end
    end

    it "replaces the refresh token on use, and ends the connection if an old one returns" do
      client_id, tokens = connect
      post "/oauth/token", params: { grant_type: "refresh_token", client_id: client_id, refresh_token: tokens["refresh_token"] }
      fresh = response.parsed_body
      expect(response).to have_http_status(:ok)
      expect(fresh["refresh_token"]).not_to eq(tokens["refresh_token"])

      get "/v1/profile", headers: { "Authorization" => "Bearer #{tokens["access_token"]}" }
      expect(response).to have_http_status(:unauthorized)

      post "/oauth/token", params: { grant_type: "refresh_token", client_id: client_id, refresh_token: tokens["refresh_token"] }
      expect(response.parsed_body["error"]).to eq("invalid_grant")
      get "/v1/profile", headers: { "Authorization" => "Bearer #{fresh["access_token"]}" }
      expect(response).to have_http_status(:unauthorized)
    end

    it "is refused for a suspended account" do
      _, tokens = connect
      user.update_column(:disabled_at, Time.current)
      get "/v1/profile", headers: { "Authorization" => "Bearer #{tokens["access_token"]}" }
      expect(response).to have_http_status(:unauthorized)
    end

    it "revokes on request" do
      _, tokens = connect
      post "/oauth/revoke", params: { token: tokens["refresh_token"] }
      expect(response).to have_http_status(:ok)
      get "/v1/profile", headers: { "Authorization" => "Bearer #{tokens["access_token"]}" }
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "what an agent token may not do" do
    it "cannot create an API key or delete the account" do
      _, tokens = connect
      headers = { "Authorization" => "Bearer #{tokens["access_token"]}" }
      post "/v1/profile/api_keys", params: { name: "sneaky" }, headers: headers
      expect(response).to have_http_status(:forbidden)
      expect(ApiKey.count).to eq(0)

      delete "/v1/profile", headers: headers
      expect(User.exists?(user.id)).to be(true)
    end
  end

  describe "connected agents" do
    it "lists connections and disconnects one" do
      _, tokens = connect
      get "/v1/profile/agent_connections", headers: auth_headers_for(user)
      connections = response.parsed_body["data"]
      expect(connections.size).to eq(1)
      expect(connections.first["attributes"]["client_name"]).to eq("Claude")

      delete "/v1/profile/agent_connections/#{connections.first["id"]}", headers: auth_headers_for(user)
      expect(response).to have_http_status(:no_content)
      get "/v1/profile", headers: { "Authorization" => "Bearer #{tokens["access_token"]}" }
      expect(response).to have_http_status(:unauthorized)
    end

    it "does not show or disconnect another person's connection" do
      connect
      grant_id = AgentOAuthToken.last.grant_id
      stranger = create(:user)
      get "/v1/profile/agent_connections", headers: auth_headers_for(stranger)
      expect(response.parsed_body["data"]).to be_empty
      delete "/v1/profile/agent_connections/#{grant_id}", headers: auth_headers_for(stranger)
      expect(response).to have_http_status(:not_found)
      expect(AgentOAuthToken.live.count).to eq(1)
    end
  end
end
