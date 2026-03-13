# frozen_string_literal: true

module Api
  module V1
    class WorkspacesController < BaseController
      before_action :set_workspace, only: [:show, :update, :destroy]
      skip_before_action :set_current_workspace

      # GET /api/v1/workspaces
      def index
        workspaces = current_user.workspaces
                                 .joins(:workspace_memberships)
                                 .where(workspace_memberships: { status: :active })

        workspaces = workspaces.search_by_name(params[:q]) if params[:q].present?

        render_paginated(workspaces.distinct, WorkspaceSerializer)
      end

      # GET /api/v1/workspaces/:id
      def show
        authorize @workspace
        render_resource(@workspace, WorkspaceSerializer, include: [:owner])
      end

      # POST /api/v1/workspaces
      def create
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
        authorize @workspace

        if @workspace.update(workspace_update_params)
          render_resource(@workspace, WorkspaceSerializer)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Update failed.",
              details: @workspace.errors.full_messages
            }
          }, status: :unprocessable_entity
        end
      end

      # DELETE /api/v1/workspaces/:id
      def destroy
        authorize @workspace
        @workspace.destroy!
        render json: { message: "Workspace deleted successfully." }, status: :ok
      end

      private

      def set_workspace
        @workspace = current_user.workspaces.find(params[:id])
      end

      def workspace_params
        params.require(:workspace).permit(:name, :slug, :description, :industry, :company_size)
      end

      def workspace_update_params
        params.require(:workspace).permit(
          :name, :description, :domain, :industry, :company_size, :logo_attachment,
          settings: [:ai_instructions, common_misspellings: [:wrong, :correct], brand_block_list: []]
        )
      end
    end
  end
end
