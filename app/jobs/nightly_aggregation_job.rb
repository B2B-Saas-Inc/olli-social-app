class NightlyAggregationJob < ApplicationJob
  queue_as :analytics

  # Runs nightly to aggregate analytics data across all workspaces.
  # Phase 2: Implement engagement scoring, workspace health calculation,
  # and usage metric rollups.
  # @param date [String] ISO date string for the aggregation date (default: yesterday)
  def perform(date = nil)
    target_date = date ? Date.parse(date) : Date.yesterday

    Rails.logger.info("[NightlyAggregationJob] Running aggregation for #{target_date}")

    Workspace.active.find_each do |workspace|
      aggregate_workspace_metrics(workspace, target_date)
    end

    Rails.logger.info("[NightlyAggregationJob] Aggregation complete for #{target_date}")
  rescue StandardError => e
    Rails.logger.error("[NightlyAggregationJob] Failed: #{e.message}")
    raise
  end

  private

  def aggregate_workspace_metrics(workspace, date)
    # Phase 2: Calculate and store:
    # - Daily active users
    # - Content published count
    # - Engagement scores per user
    # - Workspace health score update
    # - Usage quota snapshots

    Rails.logger.debug { "[NightlyAggregationJob] Aggregating workspace #{workspace.slug} for #{date}" }
  end
end
