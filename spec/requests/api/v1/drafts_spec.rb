# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Drafts API", type: :request do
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

  describe "GET /v1/workspaces/:workspace_id/drafts" do
    it "returns drafts for the workspace" do
      create(:draft, workspace: workspace, user: user, content: "Test draft")

      get "/v1/workspaces/#{workspace.slug}/drafts", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["data"].length).to eq(1)
    end

    it "filters by platform" do
      create(:draft, workspace: workspace, user: user, platform: "linkedin")
      create(:draft, workspace: workspace, user: user, platform: "twitter")

      get "/v1/workspaces/#{workspace.slug}/drafts",
        params: { platform: "linkedin" },
        headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["data"].length).to eq(1)
    end

    it "requires authentication" do
      get "/v1/workspaces/#{workspace.slug}/drafts", as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "POST /v1/workspaces/:workspace_id/drafts" do
    context "with valid params" do
      it "creates a draft" do
        expect {
          post "/v1/workspaces/#{workspace.slug}/drafts", params: {
            draft: { content: "New post content", platform: "linkedin" }
          }, headers: headers, as: :json
        }.to change(Draft, :count).by(1)

        expect(response).to have_http_status(:created)
      end

      it "assigns the current user as author" do
        post "/v1/workspaces/#{workspace.slug}/drafts", params: {
          draft: { content: "New post content", platform: "linkedin" }
        }, headers: headers, as: :json

        expect(Draft.last.user).to eq(user)
      end
    end

    context "with invalid params" do
      it "returns 422 for missing content" do
        post "/v1/workspaces/#{workspace.slug}/drafts", params: {
          draft: { content: "", platform: "linkedin" }
        }, headers: headers, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end

      it "returns 422 for content exceeding max length" do
        post "/v1/workspaces/#{workspace.slug}/drafts", params: {
          draft: { content: "x" * 10_001, platform: "linkedin" }
        }, headers: headers, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe "PATCH /v1/workspaces/:workspace_id/drafts/:id" do
    let(:draft) { create(:draft, workspace: workspace, user: user) }

    it "updates the draft" do
      patch "/v1/workspaces/#{workspace.slug}/drafts/#{draft.id}", params: {
        draft: { content: "Updated content" }
      }, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(draft.reload.content).to eq("Updated content")
    end
  end

  describe "DELETE /v1/workspaces/:workspace_id/drafts/:id" do
    let!(:draft) { create(:draft, workspace: workspace, user: user) }

    it "deletes the draft" do
      expect {
        delete "/v1/workspaces/#{workspace.slug}/drafts/#{draft.id}",
          headers: headers, as: :json
      }.to change(Draft, :count).by(-1)

      expect(response).to have_http_status(:ok)
    end
  end
end
