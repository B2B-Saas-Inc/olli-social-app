# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::WorkspaceInvitations", type: :request do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:headers) { auth_headers_for(workspace.owner) }
  let(:deliveries) { ActionMailer::Base.deliveries }
  let(:invitation) do
    workspace.workspace_invitations.create!(email: "pending@example.com", inviter: workspace.owner)
  end

  before { deliveries.clear }

  def accept_path_for(invitation)
    "/invitations/#{invitation.token}/accept"
  end

  describe "POST /v1/workspaces/:workspace_id/invitations" do
    it "creates the invitation and emails the accept link to the invitee" do
      perform_enqueued_jobs do
        post "/v1/workspaces/#{workspace.slug}/invitations",
             params: { email: "new@example.com", role: "member" }, headers: headers, as: :json
      end

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("data", "attributes", "status")).to eq("pending")
      expect(deliveries.map(&:to)).to eq([["new@example.com"]])
      expect(deliveries.last.text_part.decoded)
        .to include(accept_path_for(workspace.workspace_invitations.find_by!(email: "new@example.com")))
    end
  end

  describe "POST /v1/workspaces/:workspace_id/invitations/:id/resend" do
    it "emails the accept link again" do
      perform_enqueued_jobs do
        post "/v1/workspaces/#{workspace.slug}/invitations/#{invitation.id}/resend", headers: headers
      end

      expect(response).to have_http_status(:ok)
      expect(deliveries.map(&:to)).to eq([["pending@example.com"]])
      expect(deliveries.last.text_part.decoded).to include(accept_path_for(invitation))
    end
  end

  describe "GET /v1/workspaces/:workspace_id/invitations" do
    it "lists pending invitations" do
      invitation

      get "/v1/workspaces/#{workspace.slug}/invitations", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"].map { |row| row["attributes"].slice("email", "status") })
        .to eq([{ "email" => "pending@example.com", "status" => "pending" }])
    end
  end
end
