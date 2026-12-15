# frozen_string_literal: true

# An RSS item as a Studio template's {{tokens}} read it. The image address is
# left out on purpose: the browser draws the picture from
# GET studio/feed_items/:id/image, never from the feed's own server.
class StudioFeedItemSerializer
  include JSONAPI::Serializer

  attributes :title, :description, :author, :published_at

  attribute :link, &:url

  attribute :feed_id, &:rss_feed_id

  attribute :feed_name do |item|
    item.rss_feed.name
  end

  attribute :has_image do |item|
    item.og_image_url.present? || item.studio_image.attached?
  end
end
