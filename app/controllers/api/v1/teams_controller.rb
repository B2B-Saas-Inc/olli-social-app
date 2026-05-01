module Api
  module V1
    class TeamsController < BaseController
      before_action :set_team, only: %i[show update destroy]

      # Skip policy_scope — teams are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/teams
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        teams = current_workspace.teams.includes(:members)

        teams = teams.search_by_name(params[:q]) if params[:q].present?

        render_paginated(teams, TeamSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/teams/:id
      def show
        authorize @team
        render_resource(@team, TeamSerializer)
      end

      # POST /api/v1/workspaces/:workspace_id/teams
      def create
        authorize Team.new(workspace: current_workspace), :create?

        result = TeamService.new(current_user, current_workspace).create_team(team_params)

        if result[:success]
          render_resource(result[:team], TeamSerializer, status: :created)
        else
          render_error(result[:error], details: result[:details])
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/teams/:id
      def update
        authorize @team

        if @team.update(team_params)
          render_resource(@team, TeamSerializer)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Update failed.",
              details: @team.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/teams/:id
      def destroy
        authorize @team
        @team.destroy!
        render json: { message: "Team deleted successfully." }, status: :ok
      end

      private

      def set_team
        @team = current_workspace.teams.includes(:members).find(params[:id])
      end

      def team_params
        params.require(:team).permit(:name, :description, metadata: {})
      end
    end
  end
end
