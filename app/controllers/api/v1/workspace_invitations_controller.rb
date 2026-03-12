# frozen_string_literal: true

module Api
  module V1
    class WorkspaceInvitationsController < BaseController
      before_action :require_workspace_admin!, only: [:create, :destroy, :resend]
      before_action :set_invitation, only: [:destroy, :accept, :resend]

      # GET /api/v1/workspaces/:workspace_id/invitations
      def index
        invitations = current_workspace.workspace_invitations
                                       .includes(:inviter)
                                       .pending
                                       .order(created_at: :desc)

        render_paginated(invitations, WorkspaceInvitationSerializer)
      end

      # POST /api/v1/workspaces/:workspace_id/invitations
      def create
        result = WorkspaceService.new(current_user).invite_member(
          workspace: current_workspace,
          email: invitation_params[:email],
          role: invitation_params[:role]
        )

        if result[:success]
          render_resource(result[:invitation], WorkspaceInvitationSerializer, status: :created)
        else
          render_error(result[:error])
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/invitations/:id
      def destroy
        @invitation.destroy!
        render json: { message: "Invitation revoked successfully." }, status: :ok
      end

      # POST /api/v1/workspaces/:workspace_id/invitations/:id/resend
      def resend
        @invitation.update!(
          expires_at: 7.days.from_now,
          token: SecureRandom.urlsafe_base64(32)
        )

        # TODO: re-send invitation email when lifecycle emails are wired up
        # LifecycleEmailJob.perform_later("workspace_invitation", @invitation.id)

        render_resource(@invitation.reload, WorkspaceInvitationSerializer)
      end

      # POST /api/v1/workspaces/:workspace_id/invitations/:id/accept
      def accept
        if @invitation.accept!(current_user)
          # Notify workspace admins that a new member joined
          notify_admins_of_new_member

          render json: {
            data: WorkspaceMembershipSerializer.new(
              current_user.membership_for(current_workspace)
            ).serializable_hash[:data],
            message: "Invitation accepted successfully."
          }, status: :ok
        else
          render_error("Unable to accept invitation. It may have expired.")
        end
      end

      private

      def set_invitation
        @invitation = current_workspace.workspace_invitations.find(params[:id])
      end

      def invitation_params
        params.require(:invitation).permit(:email, :role)
      end

      def notify_admins_of_new_member
        notification_service = NotificationService.new(workspace: current_workspace)

        admin_memberships = current_workspace.workspace_memberships
                                             .where(role: [:owner, :admin], status: :active)
                                             .includes(:user)

        admin_memberships.each do |membership|
          admin = membership.user
          next if admin.id == current_user.id

          notification_service.notify(
            user: admin,
            title: "New Member Joined",
            notification_type: "invitation_accepted",
            body: "#{current_user.display_name || current_user.email} joined #{current_workspace.name}.",
            link: "/settings/members",
            metadata: {
              new_user_id: current_user.id,
              new_user_email: current_user.email
            }
          )
        end
      rescue StandardError => e
        Rails.logger.error("[WorkspaceInvitations] Failed to notify admins of new member: #{e.message}")
      end
    end
  end
end
