# frozen_string_literal: true
module Api
  module V1
    class PixelConfigsController < BaseController
      before_action :set_current_workspace
      before_action :require_pixel_tracking!
      before_action :require_workspace_admin!, only: [:create, :destroy]
      before_action :set_pixel_config, only: [:destroy, :snippet]

      # GET /api/v1/workspaces/:workspace_id/pixel_configs
      def index
        configs = current_workspace.pixel_configs.order(created_at: :desc)

        render json: PixelConfigSerializer.new(configs).serializable_hash
      end

      # POST /api/v1/workspaces/:workspace_id/pixel_configs
      def create
        config = current_workspace.pixel_configs.build(pixel_config_params)

        if config.save
          render json: PixelConfigSerializer.new(config).serializable_hash, status: :created
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Validation failed",
              details: config.errors.full_messages
            }
          }, status: :unprocessable_entity
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/pixel_configs/:id
      def destroy
        @pixel_config.destroy!
        head :no_content
      end

      # GET /api/v1/workspaces/:workspace_id/pixel_configs/:id/snippet
      def snippet
        api_base_url = ENV.fetch("API_BASE_URL", request.base_url + "/api/v1")

        snippet_html = PixelSnippetService.generate(
          pixel_id: @pixel_config.pixel_id,
          api_base_url: api_base_url
        )

        render json: { snippet: snippet_html, pixel_id: @pixel_config.pixel_id }
      end

      private

      def set_pixel_config
        @pixel_config = current_workspace.pixel_configs.find(params[:id])
      end

      def pixel_config_params
        params.require(:pixel_config).permit(:domain)
      end
    end
  end
end
