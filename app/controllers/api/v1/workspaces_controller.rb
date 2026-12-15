# frozen_string_literal: true

module Api
  module V1
    # Signed-in users can manage a workspace whose subscription lapsed. An API key
    # may read any workspace its user belongs to, update one only while its
    # subscription is current and its plan includes API access, and delete none.
    class WorkspacesController < BaseController
      # Actions that BaseController's subscription and plan checks do not cover
      # here: any key may read, and every key is refused deletion below.
      ACTIONS_WITHOUT_PLAN_CHECK = %w[show destroy].freeze

      before_action :refuse_deletion_by_api_key, only: :destroy, if: :api_key_request?

      # GET /api/v1/workspaces
      def index
        authorize Workspace

        workspaces = policy_scope(Workspace)
        workspaces = workspaces.search_by_name(params[:q]) if params[:q].present?

        render_paginated(workspaces.distinct, WorkspaceSerializer)
      end

      # GET /api/v1/workspaces/:id
      def show
        authorize current_workspace
        render_resource(current_workspace, WorkspaceSerializer, include: [:owner])
      end

      # POST /api/v1/workspaces
      def create
        authorize Workspace

        result = WorkspaceService.new(current_user).create_workspace(workspace_params)

        if result[:success]
          # Track workspace creation with PostHog
          PosthogService.track_workspace_created(user: current_user, workspace: result[:workspace])

          render_resource(result[:workspace], WorkspaceSerializer, status: :created)
        else
          render_error(result[:error], details: result[:details])
        end
      end

      # PATCH /api/v1/workspaces/:id
      def update
        authorize current_workspace

        service = WorkspaceService.new(current_user)

        if service.update_workspace(workspace: current_workspace, attributes: workspace_update_params)
          render_resource(current_workspace, WorkspaceSerializer)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Update failed.",
              details: current_workspace.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/workspaces/:id
      def destroy
        authorize current_workspace
        current_workspace.destroy!
        render json: { message: "Workspace deleted successfully." }, status: :ok
      end

      private

      # The member routes name the workspace in the path's :id. List and create
      # name none, whatever parameters they are sent.
      def workspace_identifier
        request.path_parameters[:id]
      end

      def enforce_active_subscription
        super if api_key_request? && ACTIONS_WITHOUT_PLAN_CHECK.exclude?(action_name)
      end

      def enforce_api_key_plan!
        super unless ACTIONS_WITHOUT_PLAN_CHECK.include?(action_name)
      end

      def refuse_deletion_by_api_key
        render_error("An API key cannot delete a workspace. Sign in to delete it.",
                     status: :forbidden, code: "api_key_not_allowed")
      end

      def workspace_params
        params.require(:workspace).permit(:name, :slug, :description, :industry, :company_size)
      end

      def workspace_update_params
        params.require(:workspace).permit(
          :name, :description, :domain, :industry, :company_size, :logo_attachment, :time_zone,
          settings: [:ai_instructions, :brand_voice, { common_misspellings: %i[wrong correct], brand_block_list: [] }]
        )
      end
    end
  end
end
