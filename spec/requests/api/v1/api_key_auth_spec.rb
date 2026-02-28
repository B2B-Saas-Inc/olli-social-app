# frozen_string_literal: true

require "rails_helper"

RSpec.describe "API key authentication", type: :request do
  let(:user) { create(:user) }
  let!(:result) { ApiKey.generate_for(user, name: "Test Key") }
  let(:raw_token) { result[:token] }
  let(:api_key) { result[:api_key] }

  describe "Authorization: Bearer olli_sk_... header" do
    it "authenticates the request as the key owner" do
      get "/api/v1/profile", headers: { "Authorization" => "Bearer #{raw_token}" }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "attributes", "email")).to eq(user.email)
    end

    it "updates last_used_at on successful auth" do
      expect {
        get "/api/v1/profile", headers: { "Authorization" => "Bearer #{raw_token}" }
      }.to change { api_key.reload.last_used_at }.from(nil)
    end

    it "returns 401 for an invalid API key" do
      get "/api/v1/profile",
        headers: { "Authorization" => "Bearer olli_sk_totallyfaketoken00000000000000000" }
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "X-API-Key header" do
    it "authenticates the request via X-API-Key" do
      get "/api/v1/profile", headers: { "X-API-Key" => raw_token }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "attributes", "email")).to eq(user.email)
    end

    it "returns 401 for an invalid X-API-Key" do
      get "/api/v1/profile",
        headers: { "X-API-Key" => "olli_sk_totallyfaketoken00000000000000000" }
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "JWT still works" do
    it "authenticates normally with a JWT token" do
      get "/api/v1/profile", headers: auth_headers_for(user)
      expect(response).to have_http_status(:ok)
    end
  end
end
