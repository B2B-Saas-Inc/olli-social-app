# frozen_string_literal: true

module Feed
  # Copies a Feed item's picture into Olli's storage (spec 6.3), so cards never
  # load a third party's image. Keeps the whole picture and a 640px-wide card
  # copy, and records the size so the card reserves its space.
  class ImageJob < ApplicationJob
    queue_as :default
    limits_concurrency to: 2, key: "feed_images", duration: 15.minutes

    # blob_id: a picture already stored here (a published post's image).
    def perform(item_id, blob_id = nil)
      item = FeedItem.find_by(id: item_id)
      return if item.nil? || item.dismissed? || item.image.attached?

      original, card = blob_id ? from_blob(blob_id) : LinkPreview.new.pictures(item.image_source_url)
      ext = ->(picture) { picture.content_type.split("/").last }
      item.image.attach(io: StringIO.new(original.bytes), filename: "feed-#{item.id}.#{ext[original]}",
                        content_type: original.content_type)
      item.card_image.attach(io: StringIO.new(card.bytes), filename: "feed-#{item.id}-card.#{ext[card]}",
                             content_type: card.content_type)
      item.update_columns(image_width: original.width, image_height: original.height, updated_at: Time.current)
    rescue PublicWebFetch::Unavailable
      # No picture: the card shows "No preview image" for a link, nothing for a post.
      item&.update_columns(image_source_url: nil)
    end

    private

    def from_blob(blob_id)
      blob = ActiveStorage::Blob.find(blob_id)
      raise PublicWebFetch::Unavailable unless Assets::LinkPreviewJob.vips? && blob.byte_size <= LinkPreview::IMAGE_LIMIT

      LinkPreview.new.pictures_from_bytes(blob.download)
    rescue ActiveRecord::RecordNotFound, ActiveStorage::FileNotFoundError
      raise PublicWebFetch::Unavailable
    rescue StandardError => e
      raise unless e.class.name == "Vips::Error" # rubocop:disable Style/ClassEqualityComparison -- Vips may not be loaded

      raise PublicWebFetch::Unavailable
    end
  end
end
