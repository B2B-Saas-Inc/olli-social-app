module Api
  module V1
    class AssetsController < BaseController
      before_action :set_asset, only: %i[show update destroy]

      ALLOWED_FILE_CONTENT_TYPES = %w[
        image/jpeg image/png image/gif image/webp image/svg+xml
        video/mp4 video/quicktime video/webm
        application/pdf text/plain text/csv
        application/msword
        application/vnd.openxmlformats-officedocument.wordprocessingml.document
        application/vnd.ms-excel
        application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
        application/vnd.ms-powerpoint
        application/vnd.openxmlformats-officedocument.presentationml.presentation
      ].freeze

      # Skip policy_scope — assets are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/assets
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        assets = current_workspace.assets.includes(:uploader)

        assets = assets.by_type(params[:type]) if params[:type].present?
        assets = assets.by_tag(params[:tag]) if params[:tag].present?
        assets = assets.search_by_name(params[:q]) if params[:q].present?

        assets = assets.order(created_at: :desc)

        render_paginated(assets, AssetSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/assets/:id
      def show
        authorize @asset
        render_resource(@asset, AssetSerializer, include: [:uploader])
      end

      # POST /api/v1/workspaces/:workspace_id/assets
      def create
        # Authorize before reading any params: verify_authorized rejects an early
        # return, and a malformed param must not raise ahead of the policy.
        asset = current_workspace.assets.build(uploaded_by_id: current_user.id)
        authorize asset

        if (uploaded_file = params.dig(:asset, :file)).present? && !ALLOWED_FILE_CONTENT_TYPES.include?(uploaded_file.content_type)
          return render json: {
            error: { code: "unprocessable_entity", message: "File type #{uploaded_file.content_type} is not allowed." }
          }, status: :unprocessable_content
        end

        asset.assign_attributes(asset_params.except(:file))
        asset.file.attach(params.dig(:asset, :file)) if params.dig(:asset, :file).present?

        if asset.save
          if asset.file.attached?
            asset.update_columns(
              file_size_bytes: asset.file.blob.byte_size,
              file_format: asset.file.blob.content_type
            )
          end
          render_resource(asset, AssetSerializer, status: :created)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Asset creation failed.",
              details: asset.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/assets/:id
      def update
        authorize @asset

        if @asset.update(asset_params)
          render_resource(@asset, AssetSerializer)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Update failed.",
              details: @asset.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/assets/:id
      def destroy
        authorize @asset
        if @asset.destroy
          render json: { message: "Asset deleted successfully." }, status: :ok
        else
          render_error(@asset.errors.full_messages.to_sentence, code: "ASSET_IN_USE")
        end
      end

      private

      def set_asset
        @asset = current_workspace.assets.find(params[:id])
      end

      def asset_params
        params.require(:asset).permit(:name, :asset_type, :url, :thumbnail_url, :file, tags: [])
      end
    end
  end
end
