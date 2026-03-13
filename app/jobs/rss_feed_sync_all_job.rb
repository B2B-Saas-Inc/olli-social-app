# frozen_string_literal: true

# Hourly fan-out job that enqueues one RssFeedSyncJob per workspace that has
# at least one RSS feed. Sets each feed to :pending before enqueuing.
class RssFeedSyncAllJob < ApplicationJob
  queue_as :integrations

  def perform
    workspaces = Workspace.joins(:rss_feeds).distinct

    Rails.logger.info("[RssFeedSyncAllJob] Enqueueing sync for #{workspaces.count} workspace(s)")

    workspaces.find_each do |workspace|
      workspace.rss_feeds.update_all(sync_status: RssFeed.sync_statuses[:pending])
      RssFeedSyncJob.perform_later(workspace.id)
    end
  rescue StandardError => e
    Rails.logger.error("[RssFeedSyncAllJob] Failed: #{e.message}")
    raise
  end
end
