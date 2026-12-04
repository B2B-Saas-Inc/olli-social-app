class FollowerSnapshotJob < ApplicationJob
  queue_as :default

  def perform
    Integration.where(platform: "linkedin", status: :active).find_each do |integration|
      service = Linkedin::MemberAnalyticsService.new(integration)
      follower_count = service.fetch_follower_count
      next unless follower_count

      FollowerSnapshot.find_or_create_by(
        integration: integration,
        workspace: integration.workspace,
        snapshot_date: Date.current,
        platform: "linkedin"
      ) do |snapshot|
        snapshot.follower_count = follower_count
      end

      Rails.logger.info("[FollowerSnapshotJob] Recorded #{follower_count} followers for integration #{integration.id}")
    rescue StandardError => e
      Rails.logger.error("[FollowerSnapshotJob] Error for integration #{integration.id}: #{e.class}: #{e.message}")
      Rails.error.report(e, handled: true, context: {
                           user_id: integration.user_id,
                           feature: "linkedin_sync",
                           workspace_id: integration.workspace_id,
                           integration_id: integration.id,
                           sync_stage: "follower_snapshot"
                         })
    end
  end
end
