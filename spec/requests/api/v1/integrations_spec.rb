# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Integrations API", type: :request do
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

  describe "GET /v1/workspaces/:workspace_id/integrations" do
    it "returns active integrations for the workspace" do
      create(:integration, workspace: workspace, user: user, platform: "linkedin", status: :active)
      create(:integration, workspace: workspace, user: user, platform: "twitter", status: :inactive)

      get "/v1/workspaces/#{workspace.slug}/integrations", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      # Only active integrations are returned
      expect(body["data"].length).to eq(1)
    end

    it "requires authentication" do
      get "/v1/workspaces/#{workspace.slug}/integrations", as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
