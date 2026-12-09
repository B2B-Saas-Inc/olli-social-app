# frozen_string_literal: true

module Assets
  # Saves the og:image of a link asset's page as its Library thumbnail. A page
  # without one keeps the chain icon. The image is re-encoded as a JPEG at most
  # 1200 pixels wide, so only a picture that decodes is ever stored.
  class LinkPreviewJob < ApplicationJob
    queue_as :default
    limits_concurrency to: 2, key: "asset_previews", duration: 15.minutes

    MAX_WIDTH = 1200
    MAX_PIXELS = 40_000_000

    def perform(asset_id)
      asset = Asset.find_by(id: asset_id)
      return unless asset&.asset_type_link? && asset.url.present?
      return if asset.thumbnail_kind == "cover"

      url = asset.url
      io, = LinkImage.new.fetch(url)
      jpeg = self.class.to_jpeg(io.read)
      return finish(asset, "failed") unless jpeg

      asset.reload
      # A cover uploaded, or the address changed, while the page was read.
      return if asset.thumbnail_kind == "cover" || asset.url != url

      asset.thumbnail.attach(io: StringIO.new(jpeg), filename: "#{asset.id}-link-preview.jpg", content_type: "image/jpeg")
      finish(asset, "ready", kind: "og_image")
    rescue PublicWebFetch::Unavailable
      # The page no longer names an image, so an older one no longer applies.
      if asset&.thumbnail_kind == "og_image"
        asset.thumbnail.purge
        asset.update_columns(thumbnail_kind: nil)
      end
      finish(asset, "none")
    end

    # JPEG bytes of the picture, or nil when it doesn't decode or is too large.
    def self.to_jpeg(bytes)
      return unless vips?

      header = Vips::Image.new_from_buffer(bytes, "", access: :sequential)
      return if header.width * header.height > MAX_PIXELS

      image = Vips::Image.thumbnail_buffer(bytes, MAX_WIDTH, height: MAX_WIDTH * 4, size: :down)
      image = image.flatten(background: [255, 255, 255]) if image.has_alpha?
      image = image.colourspace(:srgb) unless image.interpretation == :srgb
      image.jpegsave_buffer(Q: 85, strip: true)
    rescue Vips::Error
      nil
    end

    # Production and CI install libvips; without it no image is stored.
    def self.vips?
      require "vips"
      true
    rescue LoadError
      false
    end

    private

    def finish(asset, status, kind: nil)
      return unless asset

      changes = { preview_status: status, preview_checked_at: Time.current }
      changes[:thumbnail_kind] = kind if kind
      asset.update_columns(changes)
    end
  end
end
