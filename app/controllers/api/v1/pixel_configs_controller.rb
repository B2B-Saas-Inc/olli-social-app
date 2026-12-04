# frozen_string_literal: true

# Controller: PixelConfigsController
# Manages prospecting pixel configurations.
# Authorized via workspace membership.
module Api
  module V1
    class PixelConfigsController < BaseController
      before_action :set_current_workspace
      before_action :require_pixel_tracking!
      before_action :require_workspace_admin!, only: %i[create destroy]
      before_action :set_pixel_config, only: %i[destroy snippet]

      # Skip policy_scope - configs are scoped by workspace/plan feature
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/pixel_configs
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        configs = current_workspace.pixel_configs.order(created_at: :desc)
        render json: PixelConfigSerializer.new(configs).serializable_hash
      end

      # POST /api/v1/workspaces/:workspace_id/pixel_configs
      def create
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        config = current_workspace.pixel_configs.build(pixel_config_params)
        if config.save
          render json: PixelConfigSerializer.new(config).serializable_hash, status: :created
        else
          render json: {
            error: { code: "unprocessable_entity", message: "Validation failed", details: config.errors.full_messages }
          }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/pixel_configs/:id
      def destroy
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        @pixel_config.destroy!
        render json: { message: "Pixel config deleted." }
      end

      # GET /api/v1/workspaces/:workspace_id/pixel_configs/:id/snippet
      def snippet
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        snippet = PixelSnippetService.generate(pixel_id: @pixel_config.pixel_id, api_base_url: public_api_base_url)
        render json: { snippet: snippet, pixel_id: @pixel_config.pixel_id }
      end

      private

      # Customers paste the snippet into their own sites, so in production it
      # names the public API host, not whichever host served this request.
      def public_api_base_url
        origin = ENV["API_BASE_URL"].presence ||
                 (Rails.env.production? ? "https://api.ollisocial.com" : request.base_url)
        "#{origin.chomp("/").delete_suffix("/v1")}/v1"
      end

      def set_pixel_config
        @pixel_config = current_workspace.pixel_configs.find(params[:id])
      end

      def pixel_config_params
        params.require(:pixel_config).permit(:name, :domain)
      end
    end
  end
end
