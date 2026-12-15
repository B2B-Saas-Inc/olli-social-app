# frozen_string_literal: true

module Social
  # Keeps posts to one account apart. Checked only for API-key requests and for
  # requests that ask for it, so people scheduling in the web app are never held
  # back. Callers hold a lock on the account row while they check and save, so
  # two requests cannot both pass.
  module MinGap
    DEFAULT_MINUTES = 60
    # Events that occupy a slot: not failed ones, which never went out.
    BUSY = %i[scheduled publishing processing published].freeze

    class Violation < StandardError
      attr_reader :next_allowed_at

      def initialize(next_allowed_at)
        @next_allowed_at = next_allowed_at
        super("Posts to this account must be spaced further apart")
      end
    end

    def self.minutes_for(account)
      account.min_gap_minutes || DEFAULT_MINUTES
    end

    # Raises Violation, carrying the first time that would be allowed, when
    # another post to the account sits closer than the gap to +time+.
    def self.check!(account, time)
      gap = minutes_for(account).minutes
      return if gap.zero?

      instants = CalendarEvent.where(social_account_id: account.id, status: BUSY)
                              .where("COALESCE(published_at, scheduled_for) > ? AND COALESCE(published_at, scheduled_for) < ?",
                                     time - gap, time + gap)
                              .pluck(Arel.sql("COALESCE(published_at, scheduled_for)"))
      raise Violation, instants.max + gap if instants.any?
    end
  end
end
