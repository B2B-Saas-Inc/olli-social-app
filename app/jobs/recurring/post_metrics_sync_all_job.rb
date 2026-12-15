# frozen_string_literal: true

module Recurring
  # Enqueues a post numbers sync for each workspace with a connected network
  # that is read on a schedule. Each run first imports the posts made outside
  # Olli on those networks. X is left out: it is synced by hand.
  class PostMetricsSyncAllJob < ApplicationJob
    queue_as :default

    def perform
      workspace_ids = Integration.status_active.where(platform: PostMetrics::Sync::AUTOMATIC).distinct.pluck(:workspace_id)
      workspace_ids.each { |workspace_id| PostMetricsSyncJob.perform_later(workspace_id) }
      Rails.logger.info("[PostMetricsSyncAllJob] Enqueued sync for #{workspace_ids.size} workspaces")
    end
  end
end
