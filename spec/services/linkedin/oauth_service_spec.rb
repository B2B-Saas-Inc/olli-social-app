# frozen_string_literal: true

require "rails_helper"

RSpec.describe Linkedin::OAuthService, type: :service do
  let(:client_id) { "test_client_id" }
  let(:client_secret) { "test_client_secret" }
  let(:redirect_uri) { "https://app.test/integrations/linkedin/callback" }

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("LINKEDIN_CLIENT_ID").and_return(client_id)
    allow(ENV).to receive(:fetch).with("LINKEDIN_CLIENT_SECRET").and_return(client_secret)
    allow(ENV).to receive(:fetch).with("LINKEDIN_REDIRECT_URI").and_return(redirect_uri)
  end

  subject { described_class.new }

  describe "#authorization_url" do
    it "generates a valid LinkedIn OAuth authorization URL" do
      url = subject.authorization_url(state: "test_state_token")

      expect(url).to start_with("https://www.linkedin.com/oauth/v2/authorization")
      expect(url).to include("client_id=#{client_id}")
      expect(url).to include("redirect_uri=")
      expect(url).to include("state=test_state_token")
      expect(url).to include("response_type=code")
    end

    it "includes required OAuth scopes" do
      url = subject.authorization_url(state: "test_state")

      expect(url).to include("scope=")
      expect(url).to include("r_basicprofile")
      expect(url).to include("w_member_social")
    end
  end

  describe "#exchange_code" do
    it "exchanges an authorization code for access tokens" do
      stub_request(:post, "https://www.linkedin.com/oauth/v2/accessToken")
        .to_return(
          status: 200,
          body: {
            access_token: "new_access_token",
            refresh_token: "new_refresh_token",
            expires_in: 5184000,
            scope: "r_basicprofile w_member_social"
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      result = subject.exchange_code("test_auth_code")

      expect(result[:access_token]).to eq("new_access_token")
      expect(result[:refresh_token]).to eq("new_refresh_token")
      expect(result[:expires_at]).to be_a(ActiveSupport::TimeWithZone)
      expect(result[:scope]).to include("r_basicprofile")
    end

    it "raises error on OAuth failure" do
      stub_request(:post, "https://www.linkedin.com/oauth/v2/accessToken")
        .to_return(
          status: 400,
          body: {
            error: "invalid_grant",
            error_description: "The authorization code has expired"
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      expect {
        subject.exchange_code("expired_code")
      }.to raise_error(RuntimeError, /LinkedIn OAuth error/)
    end
  end

  describe "#refresh_token" do
    let(:workspace) { create(:workspace) }
    let(:integration) do
      create(:integration,
        workspace: workspace,
        user: workspace.owner,
        platform: "linkedin",
        refresh_token: "old_refresh_token")
    end

    it "refreshes the access token using the refresh token" do
      stub_request(:post, "https://www.linkedin.com/oauth/v2/accessToken")
        .to_return(
          status: 200,
          body: {
            access_token: "refreshed_access_token",
            refresh_token: "new_refresh_token",
            expires_in: 5184000
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      result = subject.refresh_token(integration)

      expect(result).to eq("refreshed_access_token")
      integration.reload
      expect(integration.access_token).to eq("refreshed_access_token")
      expect(integration.refresh_token).to eq("new_refresh_token")
    end

    it "raises error on refresh failure" do
      stub_request(:post, "https://www.linkedin.com/oauth/v2/accessToken")
        .to_return(
          status: 400,
          body: {
            error: "invalid_grant",
            error_description: "The refresh token is invalid"
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      expect {
        subject.refresh_token(integration)
      }.to raise_error(RuntimeError, /LinkedIn token refresh error/)
    end
  end
end
