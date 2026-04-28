# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Workspaces API", type: :request do
  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user) }

  before do
    allow(PosthogService).to receive(:identify)
    allow(PosthogService).to receive(:capture)
    allow(PosthogService).to receive(:track_workspace_created)
  end

  describe "GET /v1/workspaces" do
    it "returns workspaces the user belongs to" do
      workspace = create(:workspace, owner: user)

      get "/v1/workspaces", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["data"].length).to eq(1)
    end

    it "does not return workspaces the user does not belong to" do
      _other_workspace = create(:workspace)

      get "/v1/workspaces", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["data"]).to be_empty
    end

    it "requires authentication" do
      get "/v1/workspaces", as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "POST /v1/workspaces" do
    before do
      create(:subscription_plan, :free)
    end

    context "with valid params" do
      it "creates a workspace and returns 201" do
        expect {
          post "/v1/workspaces", params: {
            workspace: { name: "My New Workspace" }
          }, headers: headers, as: :json
        }.to change(Workspace, :count).by(1)

        expect(response).to have_http_status(:created)
      end

      it "sets the current user as owner" do
        post "/v1/workspaces", params: {
          workspace: { name: "My Workspace" }
        }, headers: headers, as: :json

        workspace = Workspace.last
        expect(workspace.owner).to eq(user)
      end

      it "creates an admin membership for the owner" do
        post "/v1/workspaces", params: {
          workspace: { name: "My Workspace" }
        }, headers: headers, as: :json

        workspace = Workspace.last
        membership = workspace.workspace_memberships.find_by(user: user)
        expect(membership.role_admin?).to be true
      end
    end

    context "with invalid params" do
      it "returns 422 for missing name" do
        post "/v1/workspaces", params: {
          workspace: { name: "" }
        }, headers: headers, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe "GET /v1/workspaces/:id" do
    let(:workspace) { create(:workspace, owner: user) }

    it "returns workspace details for authorized user" do
      get "/v1/workspaces/#{workspace.id}", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
    end

    it "returns 404 for workspace user does not belong to" do
      other_workspace = create(:workspace)

      get "/v1/workspaces/#{other_workspace.id}", headers: headers, as: :json
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "PATCH /v1/workspaces/:id" do
    let(:workspace) { create(:workspace, owner: user) }

    it "updates workspace name" do
      patch "/v1/workspaces/#{workspace.id}", params: {
        workspace: { name: "Updated Name" }
      }, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(workspace.reload.name).to eq("Updated Name")
    end

    it "returns 403 for non-admin members" do
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace, role: :member, status: :active)
      member_headers = auth_headers_for(member)

      patch "/v1/workspaces/#{workspace.id}", params: {
        workspace: { name: "Hack" }
      }, headers: member_headers, as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "DELETE /v1/workspaces/:id" do
    let(:workspace) { create(:workspace, owner: user) }

    it "deletes the workspace" do
      workspace_id = workspace.id
      delete "/v1/workspaces/#{workspace_id}", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(Workspace.find_by(id: workspace_id)).to be_nil
    end
  end
end
