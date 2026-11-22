# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::ApiKeys", type: :request do
  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user) }

  # User needs at least one workspace on a paid plan to create API keys
  let!(:team_plan) do
    SubscriptionPlan.find_or_create_by!(slug: "team") do |p|
      p.name = "Team"
      p.price_per_user_cents = 2900
      p.active = true
      p.features = []
      p.limits = {}
    end
  end
  let!(:workspace) { create(:workspace, owner: user) }
  let!(:subscription) do
    WorkspaceSubscription.create!(
      workspace: workspace,
      subscription_plan: team_plan,
      status: :active,
      user_count: 1,
      price_per_user_cents: 2900
    )
  end

  describe "GET /v1/profile/api_keys" do
    before { ApiKey.generate_for(user, name: "My Key") }

    it "returns the user's API keys" do
      get "/v1/profile/api_keys", headers: headers
      expect(response).to have_http_status(:ok)
      data = response.parsed_body["data"]
      expect(data.length).to eq(1)
      expect(data.first["attributes"]["name"]).to eq("My Key")
      expect(data.first["attributes"]).not_to have_key("token_digest")
    end

    it "returns 401 without auth" do
      get "/v1/profile/api_keys"
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "POST /v1/profile/api_keys" do
    it "creates an API key and returns the raw token once" do
      expect do
        post "/v1/profile/api_keys",
             params: { name: "My Key" },
             headers: headers
      end.to change(ApiKey, :count).by(1)

      expect(response).to have_http_status(:created)
      body = response.parsed_body
      expect(body["data"]["attributes"]["name"]).to eq("My Key")
      expect(body["token"]).to start_with("olli_sk_")
    end

    it "denies creation when the paid workspace membership is inactive" do
      user.membership_for(workspace).update!(status: :inactive)
      expect { post "/v1/profile/api_keys", params: { name: "Key" }, headers: headers }
        .not_to change(ApiKey, :count)
      expect(response).to have_http_status(:payment_required)
    end

    it "denies creation when the user is a member of the paid workspace and an admin of a free workspace" do
      user.membership_for(workspace).update!(role: :member)
      create(:workspace, owner: user)
      expect { post "/v1/profile/api_keys", params: { name: "Key" }, headers: headers }
        .not_to change(ApiKey, :count)
      expect(response).to have_http_status(:payment_required)
    end

    it "denies a key for an explicitly selected inactive membership" do
      user.membership_for(workspace).update!(status: :inactive)
      post "/v1/profile/api_keys", params: { workspace_id: workspace.id, name: "Key" }, headers: headers
      expect(response).to have_http_status(:payment_required)
      expect(user.api_keys).to be_empty
    end

    it "returns 422 without a name" do
      post "/v1/profile/api_keys", params: {}, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "returns 422 when at the 10-key limit" do
      create_list(:api_key, 10, user: user)
      post "/v1/profile/api_keys", params: { name: "One Too Many" }, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe "DELETE /v1/profile/api_keys/:id" do
    let!(:api_key) { ApiKey.generate_for(user, name: "To Delete")[:api_key] }

    it "deletes the API key" do
      expect do
        delete "/v1/profile/api_keys/#{api_key.id}", headers: headers
      end.to change(ApiKey, :count).by(-1)
      expect(response).to have_http_status(:no_content)
    end

    it "returns 404 for another user's key" do
      other_key = ApiKey.generate_for(create(:user), name: "Other")[:api_key]
      delete "/v1/profile/api_keys/#{other_key.id}", headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end
end
