# frozen_string_literal: true

module Posting
  # Open posting slots (spec 8.6). Backs GET posting_slots, Next open slot in
  # Compose and Drafts, the MCP tool and the Avatar.
  #
  # Window times are wall-clock minutes in the workspace's time zone, so each
  # day's times are built with tz.local and a daylight-saving change never
  # moves them. A slot is { at:, window_id:, window_name: }.
  class Slots
    STEP = PostingWindow::STEP
    # Posts that hold a time: waiting to go out, going out, or out.
    HOLDING = %w[scheduled publishing processing published].freeze
    NEXT_HORIZON_DAYS = 28

    # account_ids: the accounts the post goes to; none for the calendar overview.
    # author: who the post is from; nil skips the team rule.
    def initialize(workspace:, account_ids: nil, author: nil, now: Time.current)
      @workspace = workspace
      @tz = workspace.tz
      @now = now.in_time_zone(@tz)
      @account_ids = Array(account_ids).compact_blank.map(&:to_s).uniq
      @author = author
      @settings = Settings.new(workspace)
    end

    # Every open slot on the days from..to (dates in the workspace's time zone).
    def call(from:, to:)
      from = [from.to_date, @now.to_date].max
      return [] if to.to_date < from || windows.empty?

      posts = existing_posts(@tz.local(from.year, from.month, from.day) - 1.day, end_of(to.to_date) + 1.day)
      (from..to.to_date).flat_map { |day| slots_on(day, posts) }.sort_by { |slot| slot[:at] }
    end

    # Runs the block in a transaction that holds this workspace's slot lock, so
    # requests that take the next open slot go one at a time: each finds the
    # slot and saves its posts before the next looks. Find the slot inside the
    # block. Posts given an explicit time do not take the lock.
    def self.booking(workspace, &)
      ActiveRecord::Base.transaction do
        key = Zlib.crc32("posting_slots:#{workspace.id}")
        ActiveRecord::Base.connection.execute(ActiveRecord::Base.sanitize_sql_array(["SELECT pg_advisory_xact_lock(?)", key]))
        yield
      end
    end

    # The earliest open slot from now, or nil.
    def next_slot(horizon_days: NEXT_HORIZON_DAYS)
      call(from: @now.to_date, to: @now.to_date + horizon_days).first
    end

    # The windows a post may go out in.
    def eligible_windows
      @eligible_windows ||= windows.select { |window| eligible?(window) }
    end

    private

    def windows
      @windows ||= @workspace.posting_windows.includes(:team).order(:start_minute, :position, :created_at).to_a
    end

    def slots_on(day, posts)
      weekday = (day.wday + 6) % 7
      todays = eligible_windows.select { |window| window.on?(weekday) && window.platforms.any? }
      todays.flat_map do |window|
        candidates(window, day, todays, posts).map { |at| { at: at, window_id: window.id, window_name: window.name } }
      end
    end

    # The times this window offers on this day, in order.
    def candidates(window, day, todays, posts)
      earliest = earliest_minute(day)
      return [] if earliest.nil? || earliest >= window.end_minute

      owned = ->(minute) { owner(todays, minute) == window }
      if window.spread?
        spread(window, day, posts, earliest, owned)
      else
        window.times_inside.filter_map do |minute|
          at = at(day, minute)
          at if minute >= earliest && owned.call(minute) && clear_of?(at, posts)
        end
      end
    end

    def spread(window, day, posts, earliest, owned)
      gap = [window.min_gap_minutes.to_i, STEP].max
      held = posts.count { |post| inside?(window, day, post) }
      found = []
      minute = [window.start_minute, earliest].max
      minute += STEP - (minute % STEP) unless (minute % STEP).zero?
      while minute < window.end_minute && held + found.size < window.max_posts.to_i
        at = at(day, minute)
        if owned.call(minute) && clear_of?(at, posts) && apart?(at, window_times(window, day, posts) + found, window.min_gap_minutes.to_i)
          found << at
          minute += gap
        else
          minute += STEP
        end
      end
      found
    end

    # The window that takes a time where windows overlap: the one that starts
    # first, then the lower position (they are already in that order).
    def owner(todays, minute)
      todays.find { |window| window.covers?(minute) }
    end

    # Nil when the day is past; 0 for a later day; on today, now rounded up to
    # the next 15 minutes.
    def earliest_minute(day)
      return if day < @now.to_date
      return 0 if day > @now.to_date

      minute = (@now.hour * 60) + @now.min + (@now.sec.positive? ? 1 : 0)
      rounded = ((minute + STEP - 1) / STEP) * STEP
      rounded < 1440 ? rounded : nil
    end

    def at(day, minute)
      @tz.local(day.year, day.month, day.day, minute / 60, minute % 60)
    end

    def end_of(day)
      @tz.local(day.year, day.month, day.day).end_of_day
    end

    # Whether a time keeps the workspace's minimum gap to every post it is compared with.
    def clear_of?(time, posts)
      apart?(time, posts.pluck(:at), @settings.min_gap_minutes)
    end

    def apart?(time, times, gap)
      distance = [gap, 1].max.minutes
      times.none? { |other| (other - time).abs < distance }
    end

    def window_times(window, day, posts)
      posts.select { |post| inside?(window, day, post) }.pluck(:at)
    end

    def inside?(window, day, post)
      local = post[:at].in_time_zone(@tz)
      local.to_date == day && window.covers?((local.hour * 60) + local.min)
    end

    # The posts a slot is compared with (8.6 step 3): with scope "account", only
    # those sharing an account with the post; with no accounts, all of them.
    def existing_posts(from, to)
      scope = @workspace.calendar_events.where.not(social_account_id: nil)
                        .where(status: HOLDING, scheduled_for: from..to)
      scope = scope.where(social_account_id: @account_ids) if @account_ids.any? && @settings.min_gap_scope == "account"
      scope.pluck(:scheduled_for).map { |time| { at: time } }
    end

    def eligible?(window)
      return false if platforms.any? && (platforms - window.platforms).any?

      @author.nil? || window.open_to?(@author)
    end

    def platforms
      @platforms ||= @account_ids.any? ? @workspace.social_accounts.where(id: @account_ids).distinct.pluck(:platform) : []
    end
  end
end
