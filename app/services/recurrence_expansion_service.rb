# frozen_string_literal: true

class RecurrenceExpansionService
  MAX_OCCURRENCES = 365

  def initialize(series, scheduled_for)
    @series        = series
    @scheduled_for = scheduled_for
  end

  def call
    if weekly_with_days_of_week?
      expand_weekly_by_days
    else
      expand_standard
    end
  end

  private

  def weekly_with_days_of_week?
    @series.frequency == "weekly" && @series.days_of_week.present?
  end

  def expand_standard
    occurrences = []
    current     = @scheduled_for

    loop do
      break if occurrences.length >= MAX_OCCURRENCES
      break if @series.end_type == "by_date" && current.to_date > @series.ends_on
      break if @series.end_type == "after_occurrences" && occurrences.length >= @series.occurrences
      break if @series.end_type == "never" && occurrences.length >= MAX_OCCURRENCES

      occurrences << current
      current = advance(current)
    end

    occurrences.empty? ? [@scheduled_for] : occurrences
  end

  def expand_weekly_by_days
    occurrences = []
    target_days = @series.days_of_week.sort
    current_date = @scheduled_for.to_date
    time_of_day  = @scheduled_for

    loop do
      break if occurrences.length >= MAX_OCCURRENCES
      break if @series.end_type == "by_date" && current_date > @series.ends_on
      break if @series.end_type == "after_occurrences" && occurrences.length >= @series.occurrences

      if target_days.include?(current_date.wday)
        occurrence_datetime = time_of_day.change(year: current_date.year, month: current_date.month, day: current_date.day)
        occurrences << occurrence_datetime
      end

      # Advance to next day; if we just finished a week (Saturday), skip ahead by (interval - 1) weeks
      next_date = current_date + 1.day
      if current_date.wday == 6 && @series.interval > 1
        next_date = current_date + 1.day + ((@series.interval - 1) * 7).days
      end
      current_date = next_date
    end

    occurrences.empty? ? [@scheduled_for] : occurrences
  end

  def advance(datetime)
    n = @series.interval
    case @series.frequency
    when "daily"   then n.days.since(datetime)
    when "weekly"  then n.weeks.since(datetime)
    when "monthly" then n.months.since(datetime)
    else raise ArgumentError, "unsupported frequency: #{@series.frequency.inspect}"
    end
  end
end
