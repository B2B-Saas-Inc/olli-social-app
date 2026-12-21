# frozen_string_literal: true

module Api
  module V1
    # Gets a video into the Library without it passing through this API (upload
    # straight to storage, or fetched from a public link). See Assets::VideoUpload.
    class AssetVideoUploadsController < BaseController
      # POST /api/v1/workspaces/:workspace_id/assets/start_upload
      # Hands out a short-lived address to PUT a video to.
      def start
        authorize new_asset, :create?
        upload = params.require(:upload)
        raise ActionController::ParameterMissing, :upload unless upload.is_a?(ActionController::Parameters)

        started = video_upload.start(filename: upload[:filename], content_type: upload[:content_type],
                                     byte_size: upload[:byte_size], checksum: upload[:checksum])
        render json: { data: started }, status: :created
      rescue Assets::VideoUpload::Refused => e
        render_refusal(e.message)
      end

      # POST /api/v1/workspaces/:workspace_id/assets/finish_upload
      # Turns a video uploaded to the address from start into an asset.
      def finish
        asset = new_asset
        authorize asset, :create?
        blob, type = video_upload.claim(params.require(:signed_id))
        blob.update!(content_type: type)
        asset.assign_attributes(name: params[:name].presence&.to_s || blob.filename.base, asset_type: :video, tags: tags)
        asset.file.attach(blob)
        return render_asset_errors(asset) unless asset.save

        asset.update_columns(file_size_bytes: blob.byte_size, file_format: blob.content_type)
        asset.queue_preview
        render_resource(asset, AssetSerializer, status: :created)
      rescue Assets::VideoUpload::Refused => e
        render_refusal(e.message)
      end

      # POST /api/v1/workspaces/:workspace_id/assets/import
      # Creates a video asset now and fetches the file from a public link in the background.
      def import
        asset = new_asset
        authorize asset, :create?
        link = params.require(:url)
        return render_refusal("url must be a public http or https address.") unless public_link?(link)

        asset.assign_attributes(name: params[:name].presence&.to_s || File.basename(URI.parse(link).path.to_s).presence || "Imported video",
                                asset_type: :video, source_url: link, tags: tags,
                                preview_status: "pending", preview_checked_at: Time.current)
        return render_asset_errors(asset) unless asset.save

        Assets::ImportJob.perform_later(asset.id)
        render_resource(asset, AssetSerializer, status: :accepted)
      rescue URI::InvalidURIError
        render_refusal("url must be a public http or https address.")
      end

      private

      def new_asset
        current_workspace.assets.build(uploaded_by_id: current_user.id)
      end

      def video_upload
        Assets::VideoUpload.new(workspace: current_workspace, user: current_user)
      end

      def tags
        Array(params[:tags]).grep(String)
      end

      def public_link?(link)
        link.is_a?(String) && link.bytesize <= 4096 && link.match?(%r{\Ahttps?://}i)
      end

      def render_refusal(message)
        render json: { error: { code: "unprocessable_entity", message: message } }, status: :unprocessable_content
      end

      def render_asset_errors(asset)
        render json: { error: { code: "unprocessable_entity", message: "Asset creation failed.", details: asset.errors.full_messages } },
               status: :unprocessable_content
      end
    end
  end
end
