# frozen_string_literal: true

module Goals
  # One goal's progress in its current period (spec 9.1), worked out when read:
  # the number so far, whether it is met, the days left, a line on what
  # counted, and a hint where one helps.
  class Progress
    def initialize(goal, period: nil, activity: nil)
      @goal = goal
      @period = period || Period.new(goal.workspace)
      @activity = activity || Activity.new(goal.workspace, goal.user)
      @range = @period.range(goal.period)
    end

    def progress
      @progress ||= case @goal.kind
                    when "publish_posts" then published.size
                    when "join_amplifications" then @activity.joins_in(@range).count
                    else impressions.sum
                    end
    end

    def met? = progress >= @goal.target

    # Behind when the share done is less than the share of the period gone.
    def behind?
      !met? && progress.fdiv(@goal.target) < @period.elapsed(@goal.period)
    end

    def days_left = @period.days_left(@goal.period)

    # Sends goal_met once per goal and period (spec 17), the first time its
    # progress is seen at or past the target. Every kind: posts, joins and reach.
    # Reach is only known when read, so reads are where a goal is noticed met.
    def record_met
      return unless met?

      key = "goals/met/#{@goal.id}/#{@range.begin.to_date.iso8601}"
      return if Rails.cache.exist?(key)

      Rails.cache.write(key, true, expires_in: 40.days)
      ProductEvent.capture("goal_met", user: @goal.user, workspace: @goal.workspace,
                                       properties: { kind: @goal.kind, period: @goal.period })
    end

    def as_json(*)
      {
        id: @goal.id, kind: @goal.kind, target: @goal.target, period: @goal.period,
        sentence: @goal.sentence(at: @period.now), progress: progress, met: met?, behind: behind?,
        days_left: days_left, period_starts_at: @range.begin.iso8601, period_ends_at: @range.end.iso8601,
        detail: detail, hint: hint, created_at: @goal.created_at&.iso8601
      }
    end

    private

    def published = @published ||= @activity.published_times(@range)
    def impressions = @impressions ||= @activity.impressions_by_post(@range)

    def detail
      case @goal.kind
      when "publish_posts" then publish_detail
      when "join_amplifications" then ends_line
      else reach_detail
      end
    end

    def publish_detail
      return "Nothing published yet. #{ends_line}" if published.empty?

      dates = published.map { |time| Words.short_date(time.in_time_zone(@goal.workspace.tz)) }.uniq
      "#{dates.last(4).to_sentence(last_word_connector: " and ", two_words_connector: " and ")} counted. #{ends_line}"
    end

    def reach_detail
      return "No impressions yet this month." if impressions.empty?

      numbers = impressions.first(4).map { |count| count.to_fs(:delimited) }
      "#{numbers.to_sentence(last_word_connector: " and ", two_words_connector: " and ")} so far, from #{Words.count(impressions.size, "post")}."
    end

    def ends_line
      @goal.period == "week" ? "The week ends Sunday." : "The month ends #{Words.short_date(@range.end)}."
    end

    def hint
      return unless @goal.kind == "join_amplifications" && !met?

      open = @activity.open_requests.count
      if open.zero?
        "No request is open now."
      else
        "#{Words.count(open, "request").capitalize} #{open == 1 ? "is" : "are"} open now."
      end
    end
  end
end
