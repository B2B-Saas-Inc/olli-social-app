# frozen_string_literal: true

module Api
  module V1
    class IndustriesController < BaseController
      before_action :set_industry, only: [:show, :update, :destroy]

      # GET /api/v1/workspaces/:workspace_id/industries
      def index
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

      private

      def set_industry
        @industry = current_workspace.industries.find(params[:id])
      end

      def industry_params
        params.require(:industry).permit(:name)
      end
    end
  end
end
