# frozen_string_literal: true

# Reads each employee's personal LinkedIn post analytics through their own
# connection (see Linkedin::MemberAnalyticsSync). LinkedinSyncJob queues it.
class LinkedinMemberAnalyticsJob < ApplicationJob
  queue_as :analytics

  # One run per workspace at a time; a second one waits, then finds the posts fresh.
  limits_concurrency to: 1, duration: 30.minutes, key: ->(workspace_id) { "linkedin_member_analytics_#{workspace_id}" }

  def perform(workspace_id)
    workspace = Workspace.find_by(id: workspace_id)
    return unless workspace

    result = Linkedin::MemberAnalyticsSync.new(workspace).call
    Rails.logger.info("[LinkedinMemberAnalyticsJob] workspace #{workspace_id}: #{result.synced} posts read, " \
                      "#{result.failed} connections failed")
  end
end
