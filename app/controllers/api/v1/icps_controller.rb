# frozen_string_literal: true

module Api
  module V1
    class IcpsController < BaseController
      before_action :set_icp, only: [:show, :update, :destroy]

      # Skip policy_scope — ICPs are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/icps
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        icps = current_workspace.icps
        icps = icps.search_by_name(params[:q]) if params[:q].present?
        icps = icps.order(created_at: :desc)
        render_paginated(icps, ::ICPSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/icps/:id
      def show
        authorize @icp
        render_resource(@icp, ::ICPSerializer)
      end

      # POST /api/v1/workspaces/:workspace_id/icps
      def create
        @icp = current_workspace.icps.build(icp_params)
        @icp.workspace = current_workspace
        @icp.creator = current_user
        authorize @icp
        if @icp.save
          render_resource(@icp, ::ICPSerializer, status: :created)
        else
          render_error("Validation failed", details: @icp.errors.full_messages)
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/icps/:id
      def update
        authorize @icp
        if @icp.update(icp_params)
          render_resource(@icp, ::ICPSerializer)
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

      # POST /api/v1/workspaces/:workspace_id/icps/import
      def import
        authorize current_workspace.icps.build(workspace: current_workspace), :create?
        return render_error("No file provided") unless params[:file].present?

        imported, errors = import_csv(params[:file]) do |name, description, criteria|
          current_workspace.icps.create(
            name: name,
            description: description,
            criteria: criteria,
            workspace: current_workspace,
            creator: current_user
          )
        end

        render json: { imported: imported, errors: errors }, status: :ok
      rescue CSV::MalformedCSVError => e
        render_error("Invalid CSV: #{e.message}")
      end

      private

      def set_icp
        @icp = current_workspace.icps.find(params[:id])
      end

      def icp_params
        params.require(:icp).permit(:name, :description, criteria: {})
      end

      def import_csv(file)
        require "csv"
        imported = 0
        errors = []
        rows = CSV.parse(file.read, headers: true)
        groups = rows.group_by { |r| r["name"]&.strip.presence }
        groups.delete(nil)

        groups.each do |name, group_rows|
          description = group_rows.first["description"]&.strip.presence
          criteria = {}
          group_rows.each do |row|
            key = row["key"]&.strip
            value = row["value"]&.strip
            criteria[key] = value if key.present? && value.present?
          end

          record = yield(name, description, criteria)
          if record.persisted?
            imported += 1
          else
            errors << { name: name, message: record.errors.full_messages.join(", ") }
          end
        end

        [imported, errors]
      end
    end
  end
end
