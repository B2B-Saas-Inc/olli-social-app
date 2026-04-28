# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Admin Workspaces API", type: :request do
  let(:superadmin) { create(:user, :superadmin) }
  let(:regular_user) { create(:user) }
  let(:headers) { auth_headers_for(superadmin) }

  before do
    allow(PosthogService).to receive(:identify)
    allow(PosthogService).to receive(:capture)
  end

  describe "access control" do
    it "allows superadmin access" do
      get "/v1/admin/workspaces", headers: auth_headers_for(superadmin), as: :json
      expect(response).to have_http_status(:ok)
    end

    it "denies non-superadmin access with 403" do
      get "/v1/admin/workspaces", headers: auth_headers_for(regular_user), as: :json
      expect(response).to have_http_status(:forbidden)
    end

    it "denies unauthenticated access" do
      get "/v1/admin/workspaces", as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "GET /v1/admin/workspaces" do
    it "returns all workspaces for superadmin" do
      create_list(:workspace, 3)

      get "/v1/admin/workspaces", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["data"].length).to eq(3)
    end

    it "supports search by name" do
      create(:workspace, name: "Acme Corp")
      create(:workspace, name: "Other Company")

      get "/v1/admin/workspaces", params: { q: "Acme" }, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["data"].length).to eq(1)
    end
  end

  describe "POST /v1/admin/workspaces/:id/suspend" do
    let(:workspace) { create(:workspace) }

    it "suspends a workspace" do
      post "/v1/admin/workspaces/#{workspace.id}/suspend",
        params: { reason: "Policy violation" },
        headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(workspace.reload.suspended?).to be true
    end

    it "creates an audit log entry" do
      expect {
        post "/v1/admin/workspaces/#{workspace.id}/suspend",
          params: { reason: "Policy violation" },
          headers: headers, as: :json
      }.to change(AdminAuditLog, :count).by(1)
    end
  end

  describe "POST /v1/admin/workspaces/:id/unsuspend" do
    let(:workspace) { create(:workspace, suspended_at: Time.current) }

    it "unsuspends a workspace" do
      post "/v1/admin/workspaces/#{workspace.id}/unsuspend",
        headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(workspace.reload.suspended?).to be false
    end
  end

  describe "POST /v1/admin/workspaces/:id/impersonate" do
    let(:workspace) { create(:workspace) }

    it "returns a JWT token for the workspace owner" do
      post "/v1/admin/workspaces/#{workspace.id}/impersonate",
        headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["token"]).to be_present
      expect(body["user"]["email"]).to eq(workspace.owner.email)
    end

    it "creates an audit log for impersonation" do
      expect {
        post "/v1/admin/workspaces/#{workspace.id}/impersonate",
          headers: headers, as: :json
      }.to change(AdminAuditLog, :count).by(1)

      log = AdminAuditLog.last
      expect(log.action).to eq("impersonate")
      expect(log.admin).to eq(superadmin)
    end
  end
end
