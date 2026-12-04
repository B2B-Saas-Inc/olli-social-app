module Api
  module V1
    class WorkspaceMembershipsController < BaseController
      # The web app reads the member list to learn the signed-in person's role,
      # and without it hides Billing from the admins of a lapsed workspace.
      skip_before_action :enforce_active_subscription, only: :index

      before_action :set_membership, only: %i[show update destroy]

      # Skip policy_scope — memberships are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/memberships
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        memberships = current_workspace.workspace_memberships.includes(:user)

        memberships = memberships.where(status: params[:status]) if params[:status].present?
        memberships = memberships.where(role: params[:role]) if params[:role].present?

        render_paginated(memberships, WorkspaceMembershipSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/memberships/:id
      def show
        authorize @membership, policy_class: WorkspaceMembershipPolicy
        render_resource(@membership, WorkspaceMembershipSerializer)
      end

      # PATCH /api/v1/workspaces/:workspace_id/memberships/:id
      def update
        authorize @membership, policy_class: WorkspaceMembershipPolicy

        if update_membership
          render_resource(@membership, WorkspaceMembershipSerializer)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Update failed.",
              details: @membership.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/memberships/:id
      def destroy
        authorize @membership, policy_class: WorkspaceMembershipPolicy
        @membership.destroy!
        render json: { message: "Member removed successfully." }, status: :ok
      end

      # GET /api/v1/workspaces/:workspace_id/memberships/my_teams
      def my_teams
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        teams = current_user.teams.where(workspace_id: current_workspace.id)
        serialized = TeamSerializer.new(teams).serializable_hash[:data] || []
        render json: { data: serialized }
      end

      private

      # Reactivating a member takes a seat; other changes do not.
      def update_membership
        current_workspace.with_lock("FOR NO KEY UPDATE") do
          @membership.assign_attributes(membership_params)
          taking_seat = @membership.status_active? && @membership.status_changed?
          UsageEnforcementService.new(current_workspace).check_member_limit! if taking_seat
          @membership.save
        end
      end

      def set_membership
        @membership = current_workspace.workspace_memberships.find(params[:id])
      end

      def membership_params
        params.require(:membership).permit(:role, :status)
      end
    end
  end
end
