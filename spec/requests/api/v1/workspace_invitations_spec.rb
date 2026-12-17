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

  before do
    # A workspace without a plan has the Free plan's single seat.
    put_on_plan(workspace, "team")
    deliveries.clear
  end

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

  describe "POST /v1/workspaces/:workspace_id/invitations with the web app's nested payload" do
    def invite(payload)
      post "/v1/workspaces/#{workspace.slug}/invitations", params: { invitation: payload }, headers: headers, as: :json
    end

    it "creates the invitation with the requested role" do
      invite(email: "nested@example.com", role: "influencer")

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("data", "attributes").slice("email", "role"))
        .to eq("email" => "nested@example.com", "role" => "influencer")
    end

    it "defaults the role to member" do
      invite(email: "nested@example.com")

      expect(response.parsed_body.dig("data", "attributes", "role")).to eq("member")
    end

    it "returns 400 without an email" do
      invite(role: "member")

      expect(response).to have_http_status(:bad_request)
    end

    it "returns 400 when the invitation is not an object" do
      invite("nested@example.com")

      expect(response).to have_http_status(:bad_request)
    end

    it "returns 422 for an unknown role" do
      invite(email: "nested@example.com", role: "owner")

      expect(response).to have_http_status(:unprocessable_content)
      expect(workspace.workspace_invitations).to be_empty
    end
  end

  describe "POST /v1/workspaces/:workspace_id/invitations/:id/accept" do
    it "no longer exists: invitations are accepted by token" do
      post "/v1/workspaces/#{workspace.slug}/invitations/#{invitation.id}/accept", headers: headers

      expect(response).to have_http_status(:not_found)
      expect(invitation.reload).not_to be_accepted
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

  describe "team assignment" do
    let(:team) { workspace.teams.create!(name: "Marketing", creator: workspace.owner) }
    let(:invitee) { create(:user, email: "newhire@example.com") }

    def invite(team_ids)
      post "/v1/workspaces/#{workspace.slug}/invitations",
           params: { invitation: { email: invitee.email, team_ids: team_ids } }, headers: headers, as: :json
    end

    it "puts the person in the invitation's teams when they accept" do
      invite([team.id])
      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("data", "attributes", "team_ids")).to eq([team.id])

      post "/v1/invitations/#{workspace.workspace_invitations.last.token}/accept", headers: auth_headers_for(invitee)
      expect(response).to have_http_status(:ok)
      expect(team.members).to include(invitee)
    end

    it "refuses a team from another workspace" do
      foreign = create(:workspace).then { |other| other.teams.create!(name: "Theirs", creator: other.owner) }
      expect { invite([team.id, foreign.id]) }.not_to change(WorkspaceInvitation, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("UNKNOWN_TEAM")
    end

    it "skips a team deleted before the invitation is accepted" do
      invite([team.id])
      team.destroy!
      post "/v1/invitations/#{workspace.workspace_invitations.last.token}/accept", headers: auth_headers_for(invitee)
      expect(response).to have_http_status(:ok)
      expect(invitee.membership_for(workspace)).to be_present
    end
  end
end
