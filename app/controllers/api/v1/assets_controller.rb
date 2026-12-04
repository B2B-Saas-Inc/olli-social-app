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

        if (refusal = file_refusal)
          return render_file_refusal(refusal)
        end

        asset.assign_attributes(asset_params.except(:file))
        asset.file.attach(asset_params[:file]) if asset_params[:file].present?

        if asset.save
          record_file_details(asset) if asset.file.attached?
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

        if (refusal = file_refusal)
          return render_file_refusal(refusal)
        end

        if @asset.update(asset_params)
          # A file key, even a blank one, replaces or removes the attachment.
          record_file_details(@asset) if asset_params.key?(:file)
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

      # The request's asset object. A string or a list in its place is refused as
      # a missing one is.
      def asset_object
        object = params.require(:asset)
        return object if object.is_a?(ActionController::Parameters)

        raise ActionController::ParameterMissing, :asset
      end

      def asset_params
        asset_object.permit(:name, :asset_type, :url, :thumbnail_url, :file, tags: [])
      end

      # Why asset[file] is refused, or nil. Only an upload of an allowed content
      # type gets through: Active Storage would take a string as the signed ID of
      # a stored file, which nothing here has checked. A blank value is no upload
      # and is left to the action.
      def file_refusal
        file = asset_object[:file]
        return if file.nil? || file == ""
        return "asset[file] must be an uploaded file." unless file.is_a?(ActionDispatch::Http::UploadedFile)
        return if ALLOWED_FILE_CONTENT_TYPES.include?(file.content_type)

        "File type #{file.content_type} is not allowed."
      end

      def render_file_refusal(message)
        render json: { error: { code: "unprocessable_entity", message: message } }, status: :unprocessable_content
      end

      # file_size_bytes and file_format describe the attached file, and are empty
      # without one.
      def record_file_details(asset)
        blob = asset.file.blob if asset.file.attached?
        asset.update_columns(file_size_bytes: blob&.byte_size, file_format: blob&.content_type)
      end
    end
  end
end
