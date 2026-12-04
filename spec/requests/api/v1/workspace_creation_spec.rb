# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Workspace creation", type: :request do
  let(:user) { create(:user) }
  let(:workspace_params) { { name: "Acme Inc", description: "Social media team" } }
  let(:error) { response.parsed_body["error"] }

  before do
    SubscriptionPlan.find_or_create_by!(slug: "free") do |plan|
      plan.name = "Free"
      plan.price_per_user_cents = 0
      plan.active = true
      plan.features = []
      plan.limits = {}
    end
  end

  def create_workspace(params: { workspace: workspace_params }, headers: auth_headers_for(user))
    post "/v1/workspaces", params: params, headers: headers, as: :json
  end

  describe "POST /v1/workspaces" do
    it "creates a workspace the signed-in user owns and administers, on the free plan" do
      expect { create_workspace }.to change(Workspace, :count).by(1)

      expect(response).to have_http_status(:created)
      workspace = Workspace.last
      expect(workspace.owner).to eq(user)
      expect(user.membership_for(workspace)).to have_attributes(role: "admin", status: "active")
      expect(workspace.current_plan.slug).to eq("free")
    end

    # The web app builds the workspace from data.id and data.attributes, then
    # switches to it without fetching it again.
    it "returns the resource the web app reads" do
      create_workspace

      data = response.parsed_body["data"]
      expect(data["id"]).to eq(Workspace.last.id)
      expect(data["attributes"]).to include(
        "name" => "Acme Inc",
        "slug" => "acme-inc",
        "description" => "Social media team",
        "active_member_count" => 1,
        "current_plan_name" => "Free"
      )
    end

    context "with invalid attributes" do
      it "explains why and saves nothing" do
        expect { create_workspace(params: { workspace: { name: "A" } }) }.not_to change(Workspace, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(error["details"]).to include("Name is too short (minimum is 2 characters)")
        expect(WorkspaceMembership.count).to eq(0)
      end

      it "refuses a slug that is taken" do
        create(:workspace, slug: "acme-inc")

        expect { create_workspace(params: { workspace: { name: "Acme", slug: "acme-inc" } }) }
          .not_to change(Workspace, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(error["details"]).to include("Slug has already been taken")
      end

      it "refuses a request without workspace attributes" do
        expect { create_workspace(params: {}) }.not_to change(Workspace, :count)

        expect(response).to have_http_status(:bad_request)
      end
    end

    it "refuses a caller who is not signed in" do
      expect { create_workspace(headers: {}) }.not_to change(Workspace, :count)

      expect(response).to have_http_status(:unauthorized)
    end

    # The plan check on API keys covers requests inside a workspace, and there is
    # none yet here. The new workspace starts free, so the key cannot work in it.
    context "with an API key" do
      let(:headers) { { "X-API-Key" => ApiKey.generate_for(user, name: "MCP").fetch(:token) } }

      it "creates a workspace but is refused inside it until its plan includes API access" do
        create_workspace(headers: headers)

        expect(response).to have_http_status(:created)

        get "/v1/workspaces/#{Workspace.last.id}/visitor_sessions", headers: headers

        expect(response).to have_http_status(:payment_required)
      end

      it "refuses a key that does not exist" do
        expect { create_workspace(headers: { "X-API-Key" => "olli_sk_#{"0" * 64}" }) }
          .not_to change(Workspace, :count)

        expect(response).to have_http_status(:unauthorized)
      end
    end
  end
end
