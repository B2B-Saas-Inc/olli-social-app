# frozen_string_literal: true

# Syncs RSS feed items for a workspace or a single feed.
# Called after feed creation, on manual force-sync, and from RssFeedSyncAllJob.
class RssFeedSyncJob < ApplicationJob
  queue_as :integrations

  # Prevent overlapping sync jobs for the same workspace or feed scope.
  limits_concurrency to: 1, duration: 10.minutes, key: lambda { |workspace_id, rss_feed_id: nil|
    rss_feed_id ? "rss_feed_sync_feed_#{rss_feed_id}" : "rss_feed_sync_workspace_#{workspace_id}"
  }

  def perform(workspace_id, rss_feed_id: nil)
    workspace = Workspace.find_by(id: workspace_id)
    return unless workspace

    feeds = if rss_feed_id.present?
              workspace.rss_feeds.where(id: rss_feed_id)
            else
              workspace.rss_feeds
            end

    Rails.logger.info("[RssFeedSyncJob] Syncing #{feeds.count} feed(s) for workspace #{workspace_id}")

    feeds.find_each do |feed|
      RssFeedSyncService.new(feed).call
    end

    Rails.logger.info("[RssFeedSyncJob] Completed sync for workspace #{workspace_id}")
  rescue StandardError => e
    Rails.logger.error("[RssFeedSyncJob] Unexpected error for workspace #{workspace_id}: #{e.message}")
    raise
  end
end
