# frozen_string_literal: true

module Api
  module V1
    class InvitationAcceptancesController < ApplicationController
      skip_before_action :authenticate_user!, only: [:show]

      # GET /v1/invitations/:token
      # Public endpoint — returns invitation details so the frontend can show
      # "You've been invited to [workspace] by [inviter]" before requiring auth.
      def show
        invitation = WorkspaceInvitation.includes(:workspace, :inviter)
                                        .find_by!(token: params[:token])

        if invitation.expired?
          return render json: {
            error: { code: "invitation_expired", message: "This invitation has expired." }
          }, status: :gone
        end

        if invitation.accepted?
          return render json: {
            error: { code: "invitation_accepted", message: "This invitation has already been accepted." }
          }, status: :gone
        end

        render json: {
          data: {
            id: invitation.id,
            email: invitation.email,
            role: invitation.role,
            workspace_name: invitation.workspace.name,
            workspace_slug: invitation.workspace.slug,
            workspace_logo_url: invitation.workspace.logo_url,
            inviter_name: invitation.inviter.display_name || invitation.inviter.email,
            expires_at: invitation.expires_at
          }
        }
      end

      # POST /v1/invitations/:token/accept
      # Requires authentication. Accepts the invitation and creates a membership.
      def accept
        invitation = WorkspaceInvitation.includes(:workspace).find_by!(token: params[:token])

        if invitation.expired?
          return render json: {
            error: { code: "invitation_expired", message: "This invitation has expired." }
          }, status: :gone
        end

        if invitation.accepted?
          return render json: {
            error: { code: "invitation_accepted", message: "This invitation has already been accepted." }
          }, status: :gone
        end

        # Verify the invitation email matches the current user
        unless current_user.email.downcase == invitation.email.downcase
          return render json: {
            error: {
              code: "email_mismatch",
              message: "This invitation was sent to #{invitation.email}. Please sign in with that email."
            }
          }, status: :forbidden
        end

        if invitation.accept!(current_user)
          render json: {
            data: {
              workspace_id: invitation.workspace.id,
              workspace_slug: invitation.workspace.slug,
              workspace_name: invitation.workspace.name,
              role: invitation.role
            },
            message: "You've joined #{invitation.workspace.name}."
          }
        else
          render json: {
            error: { code: "acceptance_failed", message: "Unable to accept invitation." }
          }, status: :unprocessable_entity
        end
      end
    end
  end
end
