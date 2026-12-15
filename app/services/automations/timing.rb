# frozen_string_literal: true

module Automations
  # When an automation's post goes out (spec 7.1 step 5, 7.4): the next open
  # slot, 9:00 AM the next weekday, or now. The slot uses the same logic as
  # people do (8.6).
  class Timing
    # How far ahead the next open slot is looked for before the post is held in Drafts.
    SLOT_HORIZON_DAYS = 14
    NO_SLOT = "No open slot in the next 14 days, so the post is waiting in Drafts."

    # slot: the time is an open posting slot (for next_open_slot_used).
    Result = Struct.new(:at, :now, :reason, :slot, keyword_init: true) do
      def none? = at.nil? && !now
    end

    def initialize(automation, now: Time.current)
      @automation = automation
      @workspace = automation.workspace
      @now = now
    end

    def call
      case @automation.schedule_mode
      when "immediately" then Result.new(now: true)
      when "next_weekday_9am" then Result.new(at: next_weekday_nine)
      else next_open_slot
      end
    end

    private

    def next_open_slot
      slot = ::Posting::Slots.new(workspace: @workspace, account_ids: @automation.social_account_ids,
                                  author: @automation.created_by, now: @now).next_slot(horizon_days: SLOT_HORIZON_DAYS)
      return Result.new(at: slot[:at], slot: true) if slot
      # Without any windows there are no slots; the next weekday morning stands in.
      return Result.new(at: next_weekday_nine) unless @workspace.posting_windows.exists?

      Result.new(reason: NO_SLOT)
    end

    def next_weekday_nine
      day = @now.in_time_zone(@workspace.tz).to_date + 1
      day += 1 while day.saturday? || day.sunday?
      @workspace.tz.local(day.year, day.month, day.day, 9)
    end
  end
end
