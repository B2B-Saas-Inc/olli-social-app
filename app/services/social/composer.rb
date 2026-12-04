# frozen_string_literal: true

module Social
  # Creates one calendar event per chosen account: all of them or none.
  class Composer
    # Clock skew allowance for "in the future".
    PAST_TOLERANCE = 1.minute

    class Invalid < StandardError
      attr_reader :details

      def initialize(details)
        @details = details
        super(details.first)
      end
    end

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # scheduled_for: nil publishes now.
    def call(account_ids:, content:, scheduled_for: nil, media_asset: nil, campaign: nil)
      accounts = find_accounts(account_ids)
      time = scheduled_for ? parse_time(scheduled_for) : Time.current
      events = accounts.map { |account| build(account, content, time, media_asset, campaign) }

      invalid = events.reject(&:valid?)
      raise(Invalid, invalid.flat_map { |event| problems_for(event) }) if invalid.any?

      CalendarEvent.transaction { events.each(&:save!) }
      events.each { |event| Dispatcher.publish_now(event) } unless scheduled_for
      events.each(&:reload)
    end

    def parse_time(value)
      time = Time.zone.parse(value.to_s)
      raise Invalid, ["scheduled_for is not a valid date and time"] unless time
      raise Invalid, ["scheduled_for must be in the future"] if time < Time.current - PAST_TOLERANCE

      time
    rescue ArgumentError
      raise Invalid, ["scheduled_for is not a valid date and time"]
    end

    private

    def problems_for(event)
      event.errors.full_messages.map { |message| "#{event.social_account.name}: #{message}" }
    end

    def find_accounts(ids)
      ids = Array(ids).compact_blank.uniq
      raise Invalid, ["Choose at least one account to post to"] if ids.empty?

      accounts = SocialAccount.available_to(@user, @workspace).where(id: ids).includes(:integration).to_a
      raise Invalid, ["One of the chosen accounts is not available to you"] if accounts.size != ids.size

      accounts
    end

    def build(account, content, time, media_asset, campaign)
      @workspace.calendar_events.build(
        user: @user, social_account: account, content: content,
        title: content.to_s.strip.presence&.truncate(100) || "#{PostRules::NAMES.fetch(account.platform)} post",
        scheduled_for: time, status: :scheduled, media_asset: media_asset, campaign: campaign
      )
    end
  end
end
