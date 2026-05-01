module Api
  module V1
    class TeamMembershipsController < BaseController
      before_action :set_team

      # Skip policy_scope — memberships are scoped by team, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/teams/:team_id/memberships
      def index
        authorize @team, :show?

        memberships = @team.team_memberships.includes(:user)
        render_paginated(memberships, TeamMembershipSerializer, include: [:user])
      end

      # POST /api/v1/workspaces/:workspace_id/teams/:team_id/memberships
      def create
        authorize @team, :update?

        result = TeamService.new(current_user, current_workspace).add_member(
          team: @team,
          user_id: params[:user_id]
        )

        if result[:success]
          render_resource(result[:membership], TeamMembershipSerializer, status: :created)
        else
          render_error(result[:error])
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/teams/:team_id/memberships/:id
      def destroy
        authorize @team, :update?

        membership = @team.team_memberships.find(params[:id])
        membership.destroy!
        render json: { message: "Member removed from team." }, status: :ok
      end

      private

      def set_team
        @team = current_workspace.teams.find(params[:team_id])
      end
    end
  end
end
