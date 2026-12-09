# frozen_string_literal: true

module Api
  module V1
    # The workspace's colours, fonts and logo that Studio templates can switch to.
    # Members read it; admins change it.
    class StudioBrandKitsController < BaseController
      require_module :studio
      require_feature :studio

      # GET /v1/workspaces/:workspace_id/studio/brand_kit
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        render json: { data: ::Studio::BrandKit.new(current_workspace).to_h }
      end

      # PATCH /v1/workspaces/:workspace_id/studio/brand_kit
      def update
        authorize current_workspace, :update?
        kit = ::Studio::BrandKit.new(current_workspace).update!(brand_kit_params)
        render json: { data: kit }
      end

      private

      def brand_kit_params
        params.require(:brand_kit).permit(:logo_asset_id, palette: ::Studio::TemplateSchema::PALETTE_KEYS,
                                                          fonts: %i[heading body])
      end
    end
  end
end
