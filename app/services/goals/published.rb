# frozen_string_literal: true

module Goals
  # What a published post means for its author's weekly streak and goals
  # (spec 9.2, 11.11, 17). Posts an automation made are not the person's habit,
  # so they count for neither. Writes no points (D3).
  module Published
    module_function

    def call(event)
      return unless event.user && event.status_published? && FeatureFlagService.enabled?(:goals, workspace: event.workspace, user: event.user)
      return if AutomationRun.exists?(["? = ANY(calendar_event_ids)", event.id])

      Streak.new(event.workspace, event.user).published!(event.published_at || Time.current)
      track_goals_met(event)
    rescue StandardError => e
      Rails.logger.warn("[Goals::Published] CalendarEvent #{event.id}: #{e.class}")
    end

    # A publish goal can be met by this post; record it now rather than at the
    # next read.
    def track_goals_met(event)
      period = Period.new(event.workspace)
      activity = Activity.new(event.workspace, event.user)
      Goal.for_person(event.workspace, event.user).active.where(kind: "publish_posts").find_each do |goal|
        Progress.new(goal, period: period, activity: activity).record_met
      end
    end
  end
end
