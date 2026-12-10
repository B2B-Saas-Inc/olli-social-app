# frozen_string_literal: true

# Reads post numbers for one workspace from the networks named (see
# PostMetrics::Sync). LinkedIn has LinkedinSyncJob.
class PostMetricsSyncJob < ApplicationJob
  queue_as :analytics

  def perform(workspace_id, platforms = PostMetrics::Sync::AUTOMATIC, integration_ids = nil)
    workspace = Workspace.find_by(id: workspace_id)
    return unless workspace

    # A manual X sync was asked for these connections; one that is not a day old is read anyway.
    fresh_for = platforms == ["twitter"] ? 0.seconds : PostMetrics::Sync::FRESH_FOR
    result = PostMetrics::Sync.new(workspace, platforms: platforms, integration_ids: integration_ids, fresh_for: fresh_for).call
    Rails.logger.info("[PostMetricsSyncJob] workspace #{workspace_id}: #{result.synced} synced, " \
                      "#{result.skipped} skipped, #{result.failed} failed")
    Amplification::Metrics.new(workspace).call
  end
end
