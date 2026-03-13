# frozen_string_literal: true

class RecurrenceExpansionService
  MAX_OCCURRENCES = 365

  def initialize(series, scheduled_for)
    @series        = series
    @scheduled_for = scheduled_for
  end

  def call
    occurrences = []
    current     = @scheduled_for

    loop do
      break if occurrences.length >= MAX_OCCURRENCES
      break if @series.end_type == "by_date" && current.to_date > @series.ends_on
      break if @series.end_type == "after_occurrences" && occurrences.length >= @series.occurrences

      occurrences << current
      current = advance(current)
    end

    occurrences.empty? ? [@scheduled_for] : occurrences
  end

  private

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
