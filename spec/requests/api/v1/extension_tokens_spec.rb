# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Extension Tokens API", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:plan) { create(:subscription_plan, :free) }
  let!(:subscription) do
    create(:workspace_subscription, workspace: workspace, subscription_plan: plan, status: :active)
  end
  let(:headers) { auth_headers_for(user) }

  before do
    allow(PosthogService).to receive(:identify)
    allow(PosthogService).to receive(:capture)
  end

  describe "GET /v1/workspaces/:workspace_id/extension_token" do
    context "when an active token exists" do
      it "returns the token" do
        token = create(:extension_token, user: user, workspace: workspace, expires_at: 1.year.from_now)

        get "/v1/workspaces/#{workspace.slug}/extension_token", headers: headers, as: :json

        expect(response).to have_http_status(:ok)
        body = JSON.parse(response.body)
        expect(body["data"]["token"]).to eq(token.token)
      end
    end

    context "when no active token exists" do
      it "returns null data with a prompt to create one" do
        get "/v1/workspaces/#{workspace.slug}/extension_token", headers: headers, as: :json

        expect(response).to have_http_status(:ok)
        body = JSON.parse(response.body)
        expect(body["data"]).to be_nil
      end
    end
  end

  describe "POST /v1/workspaces/:workspace_id/extension_token" do
    it "creates a new extension token" do
      expect {
        post "/v1/workspaces/#{workspace.slug}/extension_token", headers: headers, as: :json
      }.to change(ExtensionToken, :count).by(1)

      expect(response).to have_http_status(:created)
      body = JSON.parse(response.body)
      expect(body["data"]["token"]).to be_present
    end

    it "revokes existing active tokens for the user" do
      old_token = create(:extension_token, user: user, workspace: workspace, expires_at: 1.year.from_now)

      post "/v1/workspaces/#{workspace.slug}/extension_token", headers: headers, as: :json

      expect(old_token.reload.expired?).to be true
    end

    it "requires admin role" do
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace, role: :member, status: :active)

      post "/v1/workspaces/#{workspace.slug}/extension_token",
        headers: auth_headers_for(member), as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "DELETE /v1/workspaces/:workspace_id/extension_token" do
    it "revokes all active tokens" do
      token = create(:extension_token, user: user, workspace: workspace, expires_at: 1.year.from_now)

      delete "/v1/workspaces/#{workspace.slug}/extension_token", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(token.reload.expired?).to be true
    end
  end
end
