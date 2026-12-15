# frozen_string_literal: true

class RssFeedItemSerializer
  include JSONAPI::Serializer

  attributes :title, :description, :author, :url, :og_image_url, :published_at, :created_at

  attribute :feed_id do |item|
    item.rss_feed_id
  end

  attribute :feed_name do |item|
    item.rss_feed.name
  end

  # campaign_ids: which campaigns the feed is associated with.
  # N+1 prevented by includes(rss_feed: :campaign_rss_feeds) in the controller.
  attribute :campaign_ids do |item|
    item.rss_feed.campaign_rss_feeds.map(&:campaign_id)
  end
end
