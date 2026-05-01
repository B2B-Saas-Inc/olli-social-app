# frozen_string_literal: true

# Controller: InvitationAcceptancesController
# Handles invitation viewing (public) and acceptance (authenticated).
# Skips Pundit since this uses token-based authorization, not resource policies.
module Api
  module V1
    class InvitationAcceptancesController < ApplicationController
      skip_before_action :authenticate_user!, only: [:show]

      # Skip Pundit - invitation acceptance uses token-based auth, not policies
      skip_after_action :verify_authorized, raise: false
      skip_after_action :verify_policy_scoped, raise: false

      # GET /v1/invitations/:token
      # Public endpoint showing invitation details before auth.
      def show
        invitation = WorkspaceInvitation.pending.find_by!(token: params[:token])
        workspace = invitation.workspace

        render json: {
          data: {
            invitation_id: invitation.id,
            workspace_name: workspace.name,
            workspace_slug: workspace.slug,
            inviter_name: invitation.inviter&.display_name || invitation.inviter&.email,
            invited_email: invitation.email,
            role: invitation.role,
            expires_at: invitation.expires_at
          }
        }
      end

      # POST /v1/invitations/:token/accept
      # Accepts the invitation and adds the user to the workspace.
      def accept
        invitation = WorkspaceInvitation.pending.find_by!(token: params[:token])

        service = InvitationService.new(invitation, current_user)
        result = service.accept!

        if result[:success]
          render json: {
            data: result[:membership],
            message: "Invitation accepted."
          }, status: :ok
        else
          render json: {
            error: { code: "unprocessable_entity", message: result[:error] }
          }, status: :unprocessable_content
        end
      end
    end
  end
end
