# frozen_string_literal: true

# Controller: WorkspaceInvitationsController
# Manages workspace invitations.
# Authorized via workspace membership (admin for mutations, member for list).
module Api
  module V1
    class WorkspaceInvitationsController < BaseController
      before_action :require_workspace_admin!, only: %i[create destroy resend]
      before_action :set_invitation, only: %i[destroy accept resend]

      # Skip policy_scope - invitations are listed with authorize check instead
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/invitations
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        invitations = current_workspace.workspace_invitations.pending.order(created_at: :desc)
        render json: { data: invitations.map { |i| serialize_invitation(i) } }
      end

      # POST /api/v1/workspaces/:workspace_id/invitations
      def create
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        invitation = current_workspace.workspace_invitations.build(
          email: params.require(:email),
          role: params.fetch(:role, "member"),
          inviter: current_user
        )

        if invitation.save
          WorkspaceMailer.invitation(invitation).deliver_later
          render json: { data: serialize_invitation(invitation) }, status: :created
        else
          render json: {
            error: { code: "unprocessable_entity", message: "Failed to create invitation.", details: invitation.errors.full_messages }
          }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/invitations/:id
      def destroy
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        @invitation.destroy!
        render json: { message: "Invitation revoked." }
      end

      # POST /api/v1/workspaces/:workspace_id/invitations/:id/accept
      def accept
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        service = InvitationService.new(@invitation, current_user)
        result = service.accept!
        if result[:success]
          render json: { data: result[:membership], message: "Invitation accepted." }
        else
          render json: { error: { code: "unprocessable_entity", message: result[:error] } }, status: :unprocessable_content
        end
      end

      # POST /api/v1/workspaces/:workspace_id/invitations/:id/resend
      def resend
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        WorkspaceMailer.invitation(@invitation).deliver_later
        render json: { message: "Invitation resent." }
      end

      private

      def set_invitation
        @invitation = current_workspace.workspace_invitations.find(params[:id])
      end

      def serialize_invitation(invitation)
        {
          id: invitation.id, type: "workspace_invitation",
          attributes: {
            email: invitation.email, role: invitation.role, status: invitation.status,
            inviter_name: invitation.inviter&.display_name,
            created_at: invitation.created_at, expires_at: invitation.expires_at
          }
        }
      end
    end
  end
end
