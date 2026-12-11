# frozen_string_literal: true

module Goals
  # A person's weekly streak (spec 9.2, 11.11): consecutive weeks, Monday to
  # Sunday in the workspace's time zone, with at least one of their posts
  # published. The current week counts as soon as a post publishes; a streak
  # only ends once a week closes with none. Kept in the week columns of
  # user_streaks, beside the day-based ones, which keep their meaning.
  class Streak
    WEEKS_SHOWN = 12

    def initialize(workspace, user, at: Time.current)
      @workspace = workspace
      @user = user
      @period = Period.new(workspace, at: at)
      @activity = Activity.new(workspace, user)
    end

    def this_monday = @period.week_start

    # The stored record, rebuilt from the person's posts the first time it is
    # read, so history from before weekly streaks existed still counts.
    def record
      @record ||= begin
        streak = UserStreak.find_or_create_by!(user_id: @user.id, workspace_id: @workspace.id)
        streak.last_active_week.nil? ? rebuild!(streak) : streak
      end
    rescue ActiveRecord::RecordNotUnique
      @record = UserStreak.find_by!(user_id: @user.id, workspace_id: @workspace.id)
    end

    # What counts now: a stored run is over once a whole week has passed with no post.
    def current_weeks
      alive?(record.last_active_week) ? record.current_weeks : 0
    end

    def this_week_counted? = record.last_active_week == this_monday

    # Called when one of the person's posts publishes.
    def published!(at)
      monday = @period.week_start(at)
      streak = record
      return streak if streak.last_active_week && streak.last_active_week >= monday

      current = streak.last_active_week == monday - 7 ? streak.current_weeks + 1 : 1
      streak.update!(current_weeks: current, longest_weeks: [streak.longest_weeks, current].max, last_active_week: monday)
      track("streak_extended", current)
      streak
    end

    # Ends a run whose last week with a post is before last week. Run by the
    # weekly job just after each week ends; safe to repeat.
    def end_if_lapsed!
      streak = UserStreak.find_by(user_id: @user.id, workspace_id: @workspace.id)
      return unless streak&.current_weeks&.positive? && !alive?(streak.last_active_week)

      weeks = streak.current_weeks
      streak.update!(current_weeks: 0)
      track("streak_ended", weeks)
    end

    def as_json(*)
      weeks = recent_weeks
      ends = @period.week_range.end
      {
        current_weeks: current_weeks, longest_weeks: [record.longest_weeks, current_weeks].max,
        this_week_counted: this_week_counted?, week_ends_at: ends.iso8601,
        weeks: weeks.map { |monday, posted| { starts_on: monday.iso8601, posted: posted } },
        helper: helper(ends)
      }
    end

    private

    def alive?(last_week)
      last_week.present? && last_week >= this_monday - 7
    end

    def recent_weeks
      since = @period.week_range(this_monday - (7 * (WEEKS_SHOWN - 1))).begin
      posted = @activity.post_weeks(since: since).to_set
      (0...WEEKS_SHOWN).map { |back| this_monday - (7 * (WEEKS_SHOWN - 1 - back)) }.map { |monday| [monday, posted.include?(monday)] }
    end

    def helper(ends)
      sunday = ends.strftime("%A, %b %-d")
      return "This week counts. Publish one next week to make it #{current_weeks + 1}." if this_week_counted?
      return "A week counts when at least one of your posts publishes. Publish one by #{sunday} to start a streak." if current_weeks.zero?

      "A week counts when at least one of your posts publishes. Publish one by #{sunday} to make it #{current_weeks + 1}."
    end

    def rebuild!(streak)
      weeks = @activity.post_weeks
      return streak if weeks.empty?

      runs = weeks.slice_when { |newer, older| newer - older != 7 }.to_a
      streak.update!(current_weeks: runs.first.size, longest_weeks: [streak.longest_weeks, runs.map(&:size).max].max,
                     last_active_week: weeks.first)
      streak
    end

    def track(event, weeks)
      PosthogService.capture(distinct_id: @user.id, event: event, properties: { workspace_id: @workspace.id, weeks: weeks })
    rescue StandardError
      nil
    end
  end
end
