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

    # scheduled_for: nil publishes now. versions holds what differs for one
    # network, keyed by platform: any of :content, :replies and :media_asset.
    def call(account_ids:, content:, scheduled_for: nil, media_asset: nil, campaign: nil, versions: {})
      time = scheduled_for ? parse_time(scheduled_for) : Time.current
      events = check(account_ids: account_ids, content: content, time: time,
                     media_asset: media_asset, campaign: campaign, versions: versions)

      CalendarEvent.transaction { events.each(&:save!) }
      events.each { |event| Dispatcher.publish_now(event) } unless scheduled_for
      events.each(&:reload)
    end

    # The unsaved events this post would become. Raises Invalid when any of them
    # would be refused.
    def check(account_ids:, content:, time: Time.current, media_asset: nil, campaign: nil, versions: {})
      accounts = find_accounts(account_ids)
      # None is saved yet, so the model cannot see the others in this request.
      raise Invalid, [XDuplicate::MESSAGE] if several_x_accounts?(accounts)

      shared = { content: content, replies: [], media_asset: media_asset }
      events = accounts.map do |account|
        build(account, shared.merge(versions.fetch(account.platform, {})), time, campaign)
      end
      invalid = events.reject(&:valid?)
      raise(Invalid, invalid.flat_map { |event| problems_for(event) }) if invalid.any?

      events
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

    def several_x_accounts?(accounts)
      accounts.select { |account| account.platform == "twitter" }.map(&:external_id).uniq.size > 1
    end

    def problems_for(event)
      event.errors.full_messages.map { |message| "#{event.social_account.name}: #{message}" }
    end

    def find_accounts(ids)
      ids = Array(ids).compact_blank.uniq
      raise Invalid, ["Choose at least one account to post to"] if ids.empty?

      accounts = SocialAccount.destinations_for(@user, @workspace).where(id: ids).includes(:integration).to_a
      raise Invalid, [refusal(ids - accounts.map(&:id))] if accounts.size != ids.size

      accounts
    end

    # Names a page only to someone who could otherwise post to it.
    def refusal(ids)
      page = SocialAccount.available_to(@user, @workspace).find_by(id: ids)
      page ? CompanyPages.refusal(page) : "One of the chosen accounts is not available to you"
    end

    # Not built through the workspace's association: an event that is only being
    # checked must not be left there for a later save to pick up.
    def build(account, version, time, campaign)
      content = version[:content]
      CalendarEvent.new(
        workspace_id: @workspace.id, user: @user, social_account: account, content: content,
        title: content.to_s.strip.presence&.truncate(100) || "#{PostRules::NAMES.fetch(account.platform)} post",
        thread_replies: version[:replies], scheduled_for: time, status: :scheduled,
        media_asset: version[:media_asset], campaign: campaign
      )
    end
  end
end
