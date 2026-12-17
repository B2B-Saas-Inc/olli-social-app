# frozen_string_literal: true

# Controller: WorkspaceInvitationsController
# Manages workspace invitations.
# Authorized via workspace membership (admin for mutations, member for list).
module Api
  module V1
    class WorkspaceInvitationsController < BaseController
      before_action :require_workspace_admin!, only: %i[create destroy resend]
      before_action :set_invitation, only: %i[destroy resend]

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
        attributes = invitation_params
        team_ids = invitation_team_ids(attributes)
        return render_error("team_ids names a team that is not in this workspace.", code: "unknown_team") unless team_ids

        invitation = current_workspace.workspace_invitations.build(
          email: attributes.require(:email),
          role: attributes.fetch(:role, "member"),
          team_ids: team_ids,
          inviter: current_user
        )

        saved = current_workspace.with_lock("FOR NO KEY UPDATE") do
          check_free_seat!
          invitation.save
        end

        if saved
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

      # POST /api/v1/workspaces/:workspace_id/invitations/:id/resend
      def resend
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        WorkspaceMailer.invitation(@invitation).deliver_later
        render json: { message: "Invitation resent." }
      end

      private

      # A pending invitation holds a seat until it is accepted or expires.
      def check_free_seat!
        UsageEnforcementService.new(current_workspace)
                               .check_member_limit!(held: current_workspace.workspace_invitations.pending.count)
      end

      def set_invitation
        @invitation = current_workspace.workspace_invitations.find(params[:id])
      end

      # The web app and MCP server nest the attributes under :invitation; flat
      # parameters are still accepted for other API callers.
      def invitation_params
        return params.permit(:email, :role, team_ids: []) unless params.key?(:invitation)

        params.expect(invitation: [:email, :role, { team_ids: [] }])
      end

      # The teams the person joins on accepting, or nil if any is not one of
      # this workspace's teams.
      def invitation_team_ids(attributes)
        ids = Array(attributes[:team_ids]).map(&:to_s).uniq
        return [] if ids.empty?

        found = current_workspace.teams.where(id: ids.grep(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)).pluck(:id)
        found if found.size == ids.size
      end

      def serialize_invitation(invitation)
        {
          id: invitation.id, type: "workspace_invitation",
          attributes: {
            email: invitation.email, role: invitation.role, status: invitation.status,
            team_ids: invitation.team_ids,
            inviter_name: invitation.inviter&.display_name,
            created_at: invitation.created_at, expires_at: invitation.expires_at
          }
        }
      end
    end
  end
end
