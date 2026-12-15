# frozen_string_literal: true

module Goals
  # Ends weekly streaks once a week closes with no post (spec 11.11). Runs every
  # hour at minute 15 and acts on workspaces where it is now Monday, 00:15 to
  # 01:14 local time, so each workspace's week ends in its own time zone. Safe
  # to repeat: a streak still alive is left alone.
  class WeeklyStreakJob < ApplicationJob
    queue_as :low_priority

    def perform(at: Time.current)
      Workspace.where(id: UserStreak.where("current_weeks > 0").select(:workspace_id)).find_each do |workspace|
        local = at.in_time_zone(workspace.tz)
        next unless local.monday? && local.hour.zero?

        UserStreak.where(workspace_id: workspace.id).where("current_weeks > 0").includes(:user).find_each do |streak|
          Streak.new(workspace, streak.user, at: at).end_if_lapsed!
        end
      end
    end
  end
end
