# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::InvitationAcceptances", type: :request do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:invitee) { create(:user, email: "invitee@example.com") }
  let(:headers) { auth_headers_for(invitee) }
  let(:invitation) do
    workspace.workspace_invitations.create!(email: "Invitee@Example.com", role: "influencer", inviter: workspace.owner)
  end

  # A workspace without a plan has the Free plan's single seat.
  before { put_on_plan(workspace, "team") }

  def accept(token: invitation.token, as: headers)
    post "/v1/invitations/#{token}/accept", headers: as
  end

  describe "POST /v1/invitations/:token/accept" do
    it "adds the invitee to the workspace with the invited role, ignoring email case" do
      accept

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"]).to eq(
        "workspace_id" => workspace.id,
        "workspace_slug" => workspace.slug,
        "workspace_name" => workspace.name,
        "role" => "influencer"
      )
      expect(invitee.membership_for(workspace)).to have_attributes(
        role: "influencer", status: "active", invited_by_id: workspace.owner_id
      )
      expect(invitation.reload).to be_accepted
    end

    it "lets a person accept the link they were emailed and then see the workspace" do
      ActionMailer::Base.deliveries.clear
      perform_enqueued_jobs do
        post "/v1/workspaces/#{workspace.slug}/invitations",
             params: { invitation: { email: invitee.email, role: "member" } },
             headers: auth_headers_for(workspace.owner), as: :json
      end
      token = ActionMailer::Base.deliveries.last.text_part.decoded[%r{/invitations/([^/\s]+)/accept}, 1]

      accept(token: token)
      get "/v1/workspaces", headers: headers

      expect(response.parsed_body["data"].pluck("id")).to eq([workspace.id])
    end

    it "refuses a signed-in user whose email is not the invited one" do
      someone_else = create(:user, email: "someone.else@example.com")

      accept(as: auth_headers_for(someone_else))

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body.dig("error", "message")).to include("Invitee@Example.com")
      expect(someone_else.membership_for(workspace)).to be_nil
      expect(invitation.reload).not_to be_accepted
    end

    it "requires a signed-in user" do
      accept(as: {})

      expect(response).to have_http_status(:unauthorized)
      expect(invitation.reload).not_to be_accepted
    end

    it "leaves an existing membership unchanged" do
      create(:workspace_membership, workspace: workspace, user: invitee, role: :member)

      accept

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("ALREADY_MEMBER")
      expect(invitee.membership_for(workspace).role).to eq("member")
      expect(invitation.reload).not_to be_accepted
    end

    it "does not reactivate an inactive membership" do
      create(:workspace_membership, :inactive, workspace: workspace, user: invitee)

      accept

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "message")).to include("inactive")
      expect(invitee.membership_for(workspace)).to be_status_inactive
    end

    it "rejects an expired invitation with a readable message" do
      invitation.update!(expires_at: 1.minute.ago)

      accept

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig("error", "message")).to eq("This invitation is no longer valid.")
      expect(invitee.membership_for(workspace)).to be_nil
    end

    it "cannot be used twice" do
      accept
      accept

      expect(response).to have_http_status(:not_found)
      expect(workspace.workspace_memberships.where(user: invitee).count).to eq(1)
    end
  end

  describe "GET /v1/invitations/:token" do
    it "gives a readable message for an unknown token" do
      get "/v1/invitations/not-a-token"

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig("error", "message")).to eq("This invitation is no longer valid.")
    end
  end
end
