# frozen_string_literal: true

# Reads post numbers for one workspace from the networks named (see
# PostMetrics::Sync). A scheduled run first imports the posts made outside Olli
# on the workspace's accounts (PostImports::Run), so they are read in the same
# run. LinkedIn has LinkedinSyncJob.
class PostMetricsSyncJob < ApplicationJob
  queue_as :analytics

  def perform(workspace_id, platforms = PostMetrics::Sync::AUTOMATIC, integration_ids = nil)
    workspace = Workspace.find_by(id: workspace_id)
    return unless workspace

    # A manual X sync was asked for these connections; one that is not a day old is read anyway.
    manual_x = platforms == ["twitter"]
    fresh_for = manual_x ? 0.seconds : PostMetrics::Sync::FRESH_FOR
    import(workspace, platforms) unless manual_x
    result = PostMetrics::Sync.new(workspace, platforms: platforms, integration_ids: integration_ids, fresh_for: fresh_for).call
    Rails.logger.info("[PostMetricsSyncJob] workspace #{workspace_id}: #{result.synced} synced, " \
                      "#{result.skipped} skipped, #{result.failed} failed")
    Amplification::Metrics.new(workspace).call
    Agents::Events.emit("metrics_synced", workspace_id: workspace.id) if result.synced.positive?
  end

  private

  # A failed import leaves the numbers of the posts already known to be read.
  def import(workspace, platforms)
    result = PostImports::Run.new(workspace, platforms: platforms).call
    Rails.logger.info("[PostMetricsSyncJob] workspace #{workspace.id}: #{result.imported} posts imported, " \
                      "#{result.updated} updated, #{result.failed} accounts failed")
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { feature: "post_import", workspace_id: workspace.id })
  end
end
