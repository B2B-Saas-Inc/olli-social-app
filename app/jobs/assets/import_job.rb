# frozen_string_literal: true

module Assets
  # Fills in a Library video from the public link it was created with. The
  # asset shows preview_status "pending" while this runs and "failed" if the
  # link did not give a video.
  class ImportJob < ApplicationJob
    queue_as :default
    limits_concurrency to: 2, key: "asset_imports", duration: 30.minutes

    EXTENSIONS = { "video/mp4" => "mp4", "video/quicktime" => "mov", "video/webm" => "webm" }.freeze

    def perform(asset_id)
      asset = Asset.find_by(id: asset_id)
      return unless asset&.asset_type_video? && asset.source_url.present? && !asset.file.attached?

      Tempfile.create(["asset-import", ".bin"], binmode: true) do |file|
        type = VideoImport.new.fetch(asset.source_url, file)
        asset.file.attach(io: file, filename: "#{asset.id}.#{EXTENSIONS.fetch(type)}", content_type: type)
      end
      blob = asset.file.blob
      asset.update_columns(file_size_bytes: blob.byte_size, file_format: blob.content_type)
      asset.queue_preview
    rescue PublicWebFetch::Unavailable
      asset&.update_columns(preview_status: "failed", preview_checked_at: Time.current)
    end
  end
end
