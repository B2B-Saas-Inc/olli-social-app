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

      # Active Storage stores the type it reads from the bytes and filename, not
      # the declared one, so that one is checked too. A file declared as plain
      # text may also turn out to be one of these.
      PLAIN_TEXT_DETECTED_CONTENT_TYPES = %w[
        text/markdown text/x-log
        application/json text/x-yaml application/xml
        text/vtt application/x-subrip text/calendar text/vcard
        application/rtf
        application/vnd.oasis.opendocument.text
        application/vnd.oasis.opendocument.spreadsheet
      ].freeze

      # Word 97 and password-protected Office files are read as a bare OLE
      # container. So are installers, hence the filename check.
      OLE_CONTENT_TYPE = "application/x-ole-storage".freeze
      OLE_EXTENSIONS = %w[.doc .dot .docx .xlsx .pptx].freeze

      # Skip policy_scope — assets are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/assets
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        assets = current_workspace.assets.includes(:uploader)

        type = filter_param(:type, :asset_type)
        query = filter_param(:q, :search)

        assets = assets.by_type(type) if type
        assets = assets.by_tag(params[:tag]) if params[:tag].present?
        assets = assets.search_by_name(query) if query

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

      # Import the same removable workspace file as a manual image upload.
      def link_image
        asset = current_workspace.assets.build(uploaded_by_id: current_user.id, asset_type: :image)
        authorize asset, :create?
        io, type = LinkImage.new.fetch(params.require(:url))
        name = "Link preview.#{type.split("/").last}"
        asset.name = name
        asset.file.attach(io: io, filename: name, content_type: type)
        asset.save!
        record_file_details(asset)
        render_resource(asset, AssetSerializer, status: :created)
      rescue LinkImage::Unavailable
        head :no_content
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

      # The first of these query params that holds text. The web and mobile apps
      # send asset_type and search; the MCP server sends type and q.
      def filter_param(*names)
        names.filter_map { |name| params[name].presence }.grep(String).first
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

      # Why asset[file] is refused, or nil. Only an upload whose declared and
      # detected content types are both allowed gets through: Active Storage would
      # take a string as the signed ID of a stored file, which nothing here has
      # checked. A blank value is no upload and is left to the action.
      def file_refusal
        file = asset_object[:file]
        return if file.nil? || file == ""
        return "asset[file] must be an uploaded file." unless file.is_a?(ActionDispatch::Http::UploadedFile)
        return content_type_refusal(file.content_type) unless ALLOWED_FILE_CONTENT_TYPES.include?(file.content_type)

        detected = detected_content_type(file)
        content_type_refusal(detected) unless allowed_detected_type?(detected, file)
      end

      # The type Active Storage will store for this upload.
      def detected_content_type(file)
        name = ActiveStorage::Filename.new(file.original_filename).to_s
        Marcel::MimeType.for(file.open, name: name, declared_type: file.content_type)
      end

      def allowed_detected_type?(detected, file)
        return OLE_EXTENSIONS.include?(File.extname(file.original_filename).downcase) if detected == OLE_CONTENT_TYPE
        return true if ALLOWED_FILE_CONTENT_TYPES.include?(detected)

        file.content_type == "text/plain" && PLAIN_TEXT_DETECTED_CONTENT_TYPES.include?(detected)
      end

      def content_type_refusal(content_type)
        "File type #{content_type} is not allowed."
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
