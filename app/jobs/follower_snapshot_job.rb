# frozen_string_literal: true

class FollowerSnapshotJob < ApplicationJob
  queue_as :default

  def perform(integration_id)
    integration = Integration.find_by(id: integration_id, platform: "linkedin", status: :active)
    return unless integration

    service = Linkedin::MemberAnalyticsService.new(integration)
    follower_count = service.fetch_follower_count
    return unless follower_count

    FollowerSnapshot.find_or_create_by(
      integration: integration,
      workspace: integration.workspace,
      snapshot_date: Date.current,
      platform: "linkedin"
    ) do |snapshot|
      snapshot.follower_count = follower_count
    end

    Rails.logger.info("[FollowerSnapshotJob] Recorded #{follower_count} followers for integration #{integration_id}")
  rescue StandardError => e
    Rails.logger.error("[FollowerSnapshotJob] Error: #{e.class}: #{e.message}")
  end
end
