# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::ApiKeys", type: :request do
  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user) }

  describe "GET /api/v1/profile/api_keys" do
    before { ApiKey.generate_for(user, name: "My Key") }

    it "returns the user's API keys" do
      get "/api/v1/profile/api_keys", headers: headers
      expect(response).to have_http_status(:ok)
      data = response.parsed_body["data"]
      expect(data.length).to eq(1)
      expect(data.first["attributes"]["name"]).to eq("My Key")
      expect(data.first["attributes"]).not_to have_key("token_digest")
    end

    it "returns 401 without auth" do
      get "/api/v1/profile/api_keys"
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "POST /api/v1/profile/api_keys" do
    it "creates an API key and returns the raw token once" do
      expect {
        post "/api/v1/profile/api_keys",
          params: { name: "My Key" },
          headers: headers
      }.to change(ApiKey, :count).by(1)

      expect(response).to have_http_status(:created)
      body = response.parsed_body
      expect(body["data"]["attributes"]["name"]).to eq("My Key")
      expect(body["token"]).to start_with("olli_sk_")
    end

    it "returns 422 without a name" do
      post "/api/v1/profile/api_keys", params: {}, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "returns 422 when at the 10-key limit" do
      create_list(:api_key, 10, user: user)
      post "/api/v1/profile/api_keys", params: { name: "One Too Many" }, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe "DELETE /api/v1/profile/api_keys/:id" do
    let!(:api_key) { ApiKey.generate_for(user, name: "To Delete")[:api_key] }

    it "deletes the API key" do
      expect {
        delete "/api/v1/profile/api_keys/#{api_key.id}", headers: headers
      }.to change(ApiKey, :count).by(-1)
      expect(response).to have_http_status(:no_content)
    end

    it "returns 404 for another user's key" do
      other_key = ApiKey.generate_for(create(:user), name: "Other")[:api_key]
      delete "/api/v1/profile/api_keys/#{other_key.id}", headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end
end
