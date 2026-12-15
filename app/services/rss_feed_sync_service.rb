# frozen_string_literal: true

# Orchestrates syncing a single RssFeed: fetches items, persists new ones as
# RssFeedItems and corresponding link Assets, updates feed metadata.
class RssFeedSyncService
  BACKFILL_WINDOW = 7.days

  def initialize(rss_feed)
    @rss_feed = rss_feed
    @feed_service = RssFeedService.new(rss_feed)
  end

  def call
    @rss_feed.update!(sync_status: :syncing)

    result = @feed_service.fetch
    persist_items(result[:items])
    update_feed_name_if_blank(result[:title])
    @rss_feed.update!(sync_status: :success, last_synced_at: Time.current, error_message: nil)
  rescue RssFeedService::ParseError, RssFeedService::UnsafeUrlError, SsrfGuard::UnsafeUrlError => e
    Rails.logger.error("[RssFeedSyncService] Sync failed for feed #{@rss_feed.id}: #{e.message}")
    @rss_feed.update!(sync_status: :error, error_message: e.message)
    # Do not re-raise — allow caller (RssFeedSyncJob) to continue with other feeds
  end

  private

  def persist_items(items)
    items.each do |item_hash|
      existing = RssFeedItem.find_by(rss_feed_id: @rss_feed.id, guid: item_hash[:guid])
      if existing
        backfill_feed(existing)
        next
      end

      item = nil
      ActiveRecord::Base.transaction do
        item = RssFeedItem.create!(
          rss_feed: @rss_feed,
          workspace_id: @rss_feed.workspace_id,
          guid: item_hash[:guid],
          url: item_hash[:url],
          title: item_hash[:title],
          description: item_hash[:description],
          author: item_hash[:author],
          og_image_url: item_hash[:og_image_url],
          og_fetched_at: item_hash[:og_fetched_at],
          published_at: item_hash[:published_at]
        )

        asset = Asset.create!(
          workspace_id: @rss_feed.workspace_id,
          uploaded_by_id: @rss_feed.creator_id,
          name: item_hash[:title].presence || item_hash[:url],
          asset_type: :link,
          source_url: item_hash[:url]
        )

        item.update!(asset_id: asset.id)
      end
      add_to_feed(item)
      start_automations(item)
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      Rails.logger.error("[RssFeedSyncService] Failed to persist item guid=#{item_hash[:guid]}: #{e.message}")
      # Continue with remaining items — one bad item should not abort the whole sync
    end
  end

  # New items go to the Feed, waiting for an admin unless the workspace turned
  # that off (spec 12.1). A Feed problem never stops the sync.
  def add_to_feed(item)
    Feed::Items.new(workspace: @rss_feed.workspace).sync_rss!(item)
  rescue StandardError => e
    Rails.logger.warn("[RssFeedSyncService] Feed item not added for #{item.id}: #{e.class}")
  end

  # Items stored before the Feed existed (or before a sync failure was fixed)
  # never reached it, because only new items are added. Recent ones are added
  # now. The window is well inside the 30 days dismissed items are kept, so a
  # dismissed item still blocks its return (Feed::Items#sync_rss! checks).
  def backfill_feed(item)
    return if (item.published_at || item.created_at) < BACKFILL_WINDOW.ago
    return if FeedItem.exists?(workspace_id: item.workspace_id, source_type: "rss_item", source_id: item.id)

    add_to_feed(item)
  end

  # Enabled automations on this feed run on the new item (spec 7.4). An
  # automation problem never stops the sync.
  def start_automations(item)
    Automations::Trigger.rss_item!(item)
  rescue StandardError => e
    Rails.logger.warn("[RssFeedSyncService] Automations not started for #{item.id}: #{e.class}")
  end

  def update_feed_name_if_blank(feed_title)
    return if @rss_feed.name.present? || feed_title.blank?

    @rss_feed.update!(name: feed_title)
  end
end
