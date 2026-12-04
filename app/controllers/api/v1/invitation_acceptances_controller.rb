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

      before_action :set_invitation

      rescue_from UsageEnforcementService::MemberLimitError do
        render_error("This workspace has no free seat. Ask a workspace admin to add one, then try again.",
                     code: "MEMBER_LIMIT_REACHED", status: :unprocessable_content)
      end

      # GET /v1/invitations/:token
      # Public endpoint showing invitation details before auth.
      def show
        workspace = @invitation.workspace

        render json: {
          data: {
            invitation_id: @invitation.id,
            workspace_name: workspace.name,
            workspace_slug: workspace.slug,
            inviter_name: @invitation.inviter&.display_name || @invitation.inviter&.email,
            invited_email: @invitation.email,
            role: @invitation.role,
            expires_at: @invitation.expires_at
          }
        }
      end

      # POST /v1/invitations/:token/accept
      # Accepts the invitation and adds the user to the workspace. The token
      # alone is not enough: the signed-in user's email must be the invited one,
      # so a forwarded or leaked link cannot hand the role to someone else.
      def accept
        unless @invitation.addressed_to?(current_user.email)
          return render_forbidden(
            "This invitation was sent to #{@invitation.email}. Sign in with that email address to accept it."
          )
        end

        membership = current_user.membership_for(@invitation.workspace)
        return render_existing_membership(membership) if membership
        return render_invalid_invitation unless @invitation.accept!(current_user)

        render json: { data: serialize_acceptance(@invitation), message: "Invitation accepted." }
      end

      private

      def set_invitation
        @invitation = WorkspaceInvitation.pending.find_by(token: params[:token])
        render_invalid_invitation unless @invitation
      end

      def render_invalid_invitation
        render_not_found("This invitation is no longer valid.")
      end

      # An invitation never changes or reactivates a membership that already
      # exists; that stays an admin action.
      def render_existing_membership(membership)
        name = membership.workspace.name
        message = if membership.status_active?
                    "You are already a member of #{name}."
                  else
                    "Your membership in #{name} is #{membership.status}. Ask a workspace admin to reactivate it."
                  end

        render_error(message, code: "ALREADY_MEMBER", status: :unprocessable_content)
      end

      def serialize_acceptance(invitation)
        workspace = invitation.workspace

        {
          workspace_id: workspace.id,
          workspace_slug: workspace.slug,
          workspace_name: workspace.name,
          role: invitation.role
        }
      end
    end
  end
end
