# frozen_string_literal: true

module Agents
  class Scheduler
    # The times the scheduling agent may suggest for one draft, worked out in
    # code. They are the open posting slots for the draft's author and network
    # (Posting::Slots), or, where the workspace has no posting windows, the
    # hours from FALLBACK_HOURS. Each one carries what the agent weighs: the
    # day and part of the day, the holiday that falls on it, how the network's
    # posts on that day and at that time did (PostMetrics::Performance), and
    # how many posts the author already has that day.
    #
    # Times within the workspace's minimum gap of a post already scheduled, or
    # of a time suggested for another draft, are left out.
    class Candidates
      HORIZON_DAYS = 14
      PER_DAY = 4
      MAX = 48
      LEAD = 1.hour
      FALLBACK_HOURS = (8..17)

      # performance: a PostMetrics::Performance result. taken: times already
      # suggested in this run.
      def initialize(draft:, performance:, taken: [], now: Time.current)
        @draft = draft
        @workspace = draft.workspace
        @tz = @workspace.tz
        @now = now
        @performance = performance
        @taken = taken
      end

      def call
        times.map { |slot| describe(slot) }
      end

      private

      def times
        held = held_times
        open = base_slots.select { |slot| slot[:at] >= @now + LEAD && clear?(slot[:at], held) }
        open.group_by { |slot| slot[:at].in_time_zone(@tz).to_date }
            .flat_map { |_, day| spread(day) }
            .first(MAX)
      end

      def base_slots
        return windowed_slots if @workspace.posting_windows.exists?

        (today..last_day).flat_map do |day|
          FALLBACK_HOURS.map { |hour| { at: @tz.local(day.year, day.month, day.day, hour), window_name: nil } }
        end
      end

      def windowed_slots
        ::Posting::Slots.new(workspace: @workspace, account_ids: account_ids, author: @draft.user, now: @now)
                        .call(from: today, to: last_day)
      end

      # At most PER_DAY of a day's times, spread across the day.
      def spread(day)
        return day if day.size <= PER_DAY

        step = (day.size - 1).fdiv(PER_DAY - 1)
        Array.new(PER_DAY) { |i| day[(i * step).round] }.uniq
      end

      def describe(slot)
        local = slot[:at].in_time_zone(@tz)
        weekday = PostMetrics::Performance::WEEKDAYS[local.wday]
        part = PostMetrics::Performance.daypart(local.hour)
        {
          "at" => slot[:at].utc.iso8601,
          "local" => local.strftime("%a %b %-d, %-l:%M %p"),
          "weekday" => weekday,
          "time_of_day" => part,
          "window" => slot[:window_name],
          "holiday" => holidays[local.to_date],
          "findings" => [finding("weekday", weekday), finding("time_of_day", part)].compact,
          "author_posts_that_day" => author_days[local.to_date].to_i
        }.compact
      end

      def finding(factor, group)
        found = findings["#{@draft.platform}.#{factor}.#{group}"]
        found&.slice("id", "posts", "lift")
      end

      def findings
        @findings ||= @performance["findings"].index_by { |f| f["id"] }
      end

      def holidays
        @holidays ||= ::Posting::Holidays.new(@workspace).between(today, last_day)
      end

      # The author's posts already holding a time, per day.
      def author_days
        @author_days ||= @workspace.calendar_events.where(user_id: @draft.user_id, status: ::Posting::Slots::HOLDING,
                                                          scheduled_for: window_range)
                                   .pluck(:scheduled_for).map { |at| at.in_time_zone(@tz).to_date }.tally
      end

      # Posts already scheduled, times suggested for other drafts, and this run's.
      def held_times
        posts = @workspace.calendar_events.where(status: ::Posting::Slots::HOLDING, scheduled_for: window_range)
                          .pluck(:scheduled_for)
        suggested = @workspace.drafts.where.not(id: @draft.id).where("schedule_suggestion ? 'at'")
                              .pluck(:schedule_suggestion).filter_map { |s| parse(s["at"]) }
        posts + suggested + @taken
      end

      def clear?(time, held)
        gap = [::Posting::Settings.new(@workspace).min_gap_minutes, 15].max.minutes
        held.none? { |other| (other - time).abs < gap }
      end

      def account_ids
        @workspace.social_accounts.status_active.where(user_id: @draft.user_id, platform: @draft.platform).pluck(:id)
      end

      def window_range = (@now - 1.day)..(@tz.local(last_day.year, last_day.month, last_day.day).end_of_day + 1.day)
      def today = @now.in_time_zone(@tz).to_date
      def last_day = today + HORIZON_DAYS

      def parse(value)
        Time.iso8601(value.to_s)
      rescue ArgumentError
        nil
      end
    end
  end
end
