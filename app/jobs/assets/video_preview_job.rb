# frozen_string_literal: true

module Assets
  # Saves a video's first frame as its Library thumbnail, and its width, height
  # and length on the file, unless someone uploaded a cover.
  class VideoPreviewJob < ApplicationJob
    queue_as :default
    limits_concurrency to: 2, key: "asset_previews", duration: 15.minutes

    def perform(asset_id)
      asset = Asset.find_by(id: asset_id)
      return unless asset&.asset_type_video? && asset.file.attached?
      return if asset.thumbnail_kind == "cover"

      blob = asset.file.blob
      frame = blob.open do |file|
        if (shape = Media::VideoFrame.probe(file.path))
          blob.update!(metadata: blob.metadata.merge(shape.compact.stringify_keys))
        end
        Media::VideoFrame.first_frame(file.path)
      end

      # Someone may have uploaded a cover while the frame was read.
      return if asset.reload.thumbnail_kind == "cover"

      if frame
        asset.thumbnail.attach(io: StringIO.new(frame), filename: "#{asset.id}-first-frame.jpg", content_type: "image/jpeg")
        asset.update_columns(thumbnail_kind: "first_frame", preview_status: "ready", preview_checked_at: Time.current)
      else
        asset.update_columns(preview_status: "failed", preview_checked_at: Time.current)
      end
    rescue ActiveStorage::FileNotFoundError
      asset&.update_columns(preview_status: "failed", preview_checked_at: Time.current)
    end
  end
end
