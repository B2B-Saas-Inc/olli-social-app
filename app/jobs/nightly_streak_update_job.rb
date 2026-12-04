# frozen_string_literal: true

class NightlyStreakUpdateJob < ApplicationJob
  queue_as :default

  def perform
    # For each active workspace member, check if they posted yesterday
    WorkspaceMembership.active_members.includes(:user, :workspace).each do |membership|
      user = membership.user
      workspace = membership.workspace

      posted_yesterday = workspace.calendar_events
                                  .where(user: user, status: :published)
                                  .where(created_at: Date.yesterday.all_day)
                                  .exists?

      streak = UserStreak.find_or_initialize_by(user: user, workspace: workspace)

      if posted_yesterday
        streak.increment!(Date.yesterday)
        AchievementService.new(user, workspace).check_and_award!
      elsif streak.persisted? && !streak.active_today?
        # Streak broken -- reset if last active was before yesterday
        streak.update!(current_streak: 0) unless streak.active_yesterday?
      end
    end
  rescue StandardError => e
    Rails.logger.error("[NightlyStreakUpdateJob] Error: #{e.class}: #{e.message}")
    Rails.error.report(e, handled: true)
  end
end
