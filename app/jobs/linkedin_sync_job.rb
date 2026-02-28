# frozen_string_literal: true

class LinkedinSyncJob < ApplicationJob
  queue_as :default

  # Sync LinkedIn metrics for all published LinkedIn posts in a workspace
  def perform(workspace_id)
    workspace = Workspace.find_by(id: workspace_id)
    return unless workspace

    integration = workspace.integrations.find_by(platform: "linkedin", status: :active)
    return unless integration

    linkedin_service = LinkedinService.new(integration)

    # Find all published LinkedIn posts that have a linkedin_post_id
    posts_to_sync = workspace.calendar_events
      .where(platform: "linkedin", status: :published)
      .where.not(linkedin_post_id: [nil, ""])

    Rails.logger.info("[LinkedinSyncJob] Syncing metrics for #{posts_to_sync.count} posts in workspace #{workspace_id}")

    posts_to_sync.find_each do |event|
      sync_post_metrics(event, linkedin_service)
    end

    # Update the integration's last_sync_at timestamp
    integration.update(last_sync_at: Time.current)
  rescue StandardError => e
    Rails.logger.error("[LinkedinSyncJob] Failed to sync workspace #{workspace_id}: #{e.message}")
    raise if retries_remaining?
  end

  private

  def sync_post_metrics(event, linkedin_service)
    response = linkedin_service.fetch_post_metrics(event.linkedin_post_id)

    return unless response[:success]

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

    Rails.logger.debug("[LinkedinSyncJob] Updated metrics for event #{event.id}: #{event.linkedin_metrics}")
  rescue StandardError => e
    Rails.logger.error("[LinkedinSyncJob] Failed to sync metrics for event #{event.id}: #{e.message}")
  end

  def retries_remaining?
    executions < 3
  end
end
