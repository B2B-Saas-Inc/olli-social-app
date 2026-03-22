# frozen_string_literal: true

class LinkedinSyncJob < ApplicationJob
  queue_as :default

  # Import LinkedIn posts (including natively posted ones) and sync their metrics
  def perform(workspace_id)
    workspace = Workspace.find_by(id: workspace_id)
    return unless workspace

    integration = workspace.integrations.find_by(platform: "linkedin", status: :active)
    return unless integration

    # Step 1: Import posts from LinkedIn (includes natively posted content)
    Linkedin::SyncService.new(integration).sync!

    # Step 2: Fetch per-post metrics for published posts missing metrics
    post_service = Linkedin::PostService.new(integration)

    # Include posts that previously synced with zero impressions (likely due to
    # URN mismatch bug) -- re-sync them if their synced_at is older than 1 hour
    # so the fixed code can populate correct impression data.
    posts_to_sync = workspace.calendar_events
      .where(platform: "linkedin", status: :published)
      .where.not(linkedin_post_id: [nil, ""])
      .where(
        "linkedin_metrics = '{}' OR linkedin_metrics IS NULL " \
        "OR linkedin_metrics->>'synced_at' IS NULL " \
        "OR linkedin_metrics->>'synced_at' < ? " \
        "OR linkedin_metrics->>'impressions' = '0'",
        1.hour.ago.iso8601
      )
      .order(scheduled_for: :desc)

    Rails.logger.info("[LinkedinSyncJob] Syncing metrics for #{posts_to_sync.count} posts in workspace #{workspace_id}")

    synced = 0
    failed = 0

    posts_to_sync.find_each do |event|
      result = sync_post_metrics(event, post_service)
      if result
        synced += 1
      else
        failed += 1
      end

      # Rate limit: LinkedIn allows ~100 calls/day for socialActions.
      # Pause briefly between calls to avoid 429.
      sleep(0.5)
    rescue Faraday::TooManyRequestsError => e
      Rails.logger.warn("[LinkedinSyncJob] Rate limited after #{synced} posts, stopping. #{e.message}")
      break
    end

    Rails.logger.info("[LinkedinSyncJob] Completed: #{synced} synced, #{failed} failed")
    integration.update(last_sync_at: Time.current)
  rescue StandardError => e
    Rails.logger.error("[LinkedinSyncJob] Failed to sync workspace #{workspace_id}: #{e.message}")
    raise if retries_remaining?
  end

  private

  def sync_post_metrics(event, post_service)
    # Pass the event's author_type so PostService uses the correct LinkedIn API
    # for fetching impressions (organization vs personal).
    response = post_service.fetch_post_metrics(
      event.linkedin_post_id,
      author_type: event.author_type
    )

    return false unless response[:success]

    metrics_data = response[:data]
    event.update!(
      linkedin_metrics: {
        "impressions" => metrics_data[:impressions].to_i,
        "likes" => metrics_data[:likes].to_i,
        "comments" => metrics_data[:comments].to_i,
        "shares" => metrics_data[:shares].to_i,
        "clicks" => metrics_data[:clicks].to_i,
        "synced_at" => Time.current.iso8601
      }
    )
    true
  rescue StandardError => e
    Rails.logger.error("[LinkedinSyncJob] Failed to sync metrics for event #{event.id}: #{e.message}")
    false
  end

  def retries_remaining?
    executions < 3
  end
end
