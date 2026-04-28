# frozen_string_literal: true

module Api
  module V1
    class IndustriesController < BaseController
      before_action :set_industry, only: [:show, :update, :destroy]

      # Skip policy_scope — industries are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/industries
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        industries = current_workspace.industries
        industries = industries.search_by_name(params[:q]) if params[:q].present?
        industries = industries.order(name: :asc)
        render_paginated(industries, IndustrySerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/industries/:id
      def show
        authorize @industry
        render_resource(@industry, IndustrySerializer)
      end

      # POST /api/v1/workspaces/:workspace_id/industries
      def create
        @industry = current_workspace.industries.build(industry_params)
        @industry.workspace = current_workspace
        @industry.creator = current_user
        authorize @industry
        if @industry.save
          render_resource(@industry, IndustrySerializer, status: :created)
        else
          render_error("Validation failed", details: @industry.errors.full_messages)
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/industries/:id
      def update
        authorize @industry
        if @industry.update(industry_params)
          render_resource(@industry, IndustrySerializer)
        else
          render_error("Validation failed", details: @industry.errors.full_messages)
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/industries/:id
      def destroy
        authorize @industry
        @industry.destroy!
        render json: { message: "Industry deleted successfully." }, status: :ok
      end

      # POST /api/v1/workspaces/:workspace_id/industries/import
      def import
        authorize current_workspace.industries.build(workspace: current_workspace), :create?
        return render_error("No file provided") unless params[:file].present?

        imported, errors = import_csv(params[:file]) do |name, description, criteria|
          current_workspace.industries.create(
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

      def set_industry
        @industry = current_workspace.industries.find(params[:id])
      end

      def industry_params
        params.require(:industry).permit(:name, :description, criteria: {})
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
