# frozen_string_literal: true

module Goals
  # Weeks and months in the workspace's time zone (spec 9.1): a week runs
  # Monday to Sunday.
  class Period
    attr_reader :now

    def initialize(workspace, at: Time.current)
      @zone = workspace.tz
      @now = at.in_time_zone(@zone)
    end

    def range(period)
      period == "week" ? week_range : @now.all_month
    end

    def week_range(monday = week_start)
      start = @zone.local(monday.year, monday.month, monday.day)
      start..start.end_of_week(:monday)
    end

    # The Monday of the week holding time (default: now).
    def week_start(time = @now)
      time.in_time_zone(@zone).to_date.beginning_of_week(:monday)
    end

    # Whole days after today until the period ends: on a Thursday a week has
    # three left (Friday, Saturday and Sunday).
    def days_left(period)
      (range(period).end.to_date - @now.to_date).to_i
    end

    # How much of the period has gone, from 0 to 1, counting today as done.
    def elapsed(period)
      range = range(period)
      total = (range.end.to_date - range.begin.to_date).to_i + 1
      ((@now.to_date - range.begin.to_date).to_i + 1).fdiv(total)
    end
  end
end
