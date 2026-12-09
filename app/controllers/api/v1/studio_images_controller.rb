# frozen_string_literal: true

module Api
  module V1
    # A Library image's bytes for the Studio canvas. Served from the API, whose
    # CORS rules the app already passes, so drawing it does not taint the canvas
    # the way a storage URL without CORS headers would.
    class StudioImagesController < BaseController
      require_module :studio
      require_feature :studio

      # GET /v1/workspaces/:workspace_id/studio/images/:id
      def show
        asset = current_workspace.assets.asset_type_image.find(params[:id])
        authorize asset, :show?
        return head :not_found unless asset.file.attached?

        expires_in 1.hour, public: false
        send_data asset.file.download, type: asset.file.content_type, disposition: "inline"
      end
    end
  end
end
