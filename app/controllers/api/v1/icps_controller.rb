# frozen_string_literal: true

module Api
  module V1
    class IcpsController < BaseController
      before_action :set_icp, only: [:show, :update, :destroy]

      # GET /api/v1/workspaces/:workspace_id/icps
      def index
        authorize current_workspace.icps.build, :index?
        icps = current_workspace.icps.includes(:creator)
        icps = icps.search_by_name(params[:q]) if params[:q].present?
        icps = icps.order(created_at: :desc)
        render_paginated(icps, IcpSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/icps/:id
      def show
        authorize @icp
        render_resource(@icp, IcpSerializer)
      end

      # POST /api/v1/workspaces/:workspace_id/icps
      def create
        @icp = current_workspace.icps.build(icp_params)
        @icp.creator = current_user
        authorize @icp
        if @icp.save
          render_resource(@icp, IcpSerializer, status: :created)
        else
          render_error("Validation failed", details: @icp.errors.full_messages)
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/icps/:id
      def update
        authorize @icp
        if @icp.update(icp_params)
          render_resource(@icp, IcpSerializer)
        else
          render_error("Validation failed", details: @icp.errors.full_messages)
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/icps/:id
      def destroy
        authorize @icp
        @icp.destroy!
        render json: { message: "ICP deleted successfully." }, status: :ok
      end

      private

      def set_icp
        @icp = current_workspace.icps.find(params[:id])
      end

      def icp_params
        params.require(:icp).permit(:name, criteria: {})
      end
    end
  end
end
