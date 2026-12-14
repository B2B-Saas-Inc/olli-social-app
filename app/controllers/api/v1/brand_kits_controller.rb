# frozen_string_literal: true

module Api
  module V1
    # The workspace's colours, fonts and logo. A font is any Google Fonts family
    # or one the workspace uploaded (BrandFontsController). Studio templates and Link in bio
    # pages draw from it, so it belongs to the company and is open to every plan.
    # Members read it; admins change it.
    class BrandKitsController < BaseController
      # GET /v1/workspaces/:workspace_id/brand_kit
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        render json: { data: ::BrandKit.new(current_workspace).to_h }
      end

      # PATCH /v1/workspaces/:workspace_id/brand_kit
      def update
        authorize current_workspace, :update?
        kit = ::BrandKit.new(current_workspace).update!(brand_kit_params)
        render json: { data: kit }
      rescue ::BrandKit::UnknownFont => e
        render_error(e.message, status: :unprocessable_content, code: "UNKNOWN_FONT")
      end

      private

      def brand_kit_params
        params.require(:brand_kit).permit(:logo_asset_id, palette: ::Studio::TemplateSchema::PALETTE_KEYS,
                                                          fonts: %i[heading body])
      end
    end
  end
end
