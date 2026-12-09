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
    # link_settings: { shorten:, skip: } for the post's links, or nil for the
    # workspace default (ShortLinks::Plan).
    def call(account_ids:, content:, scheduled_for: nil, media_asset: nil, campaign: nil, versions: {}, engagements: [], slack_amplification: nil,
             link_settings: nil)
      time = scheduled_for ? parse_time(scheduled_for) : Time.current
      events = check(account_ids: account_ids, content: content, time: time,
                     media_asset: media_asset, campaign: campaign, versions: versions, link_settings: link_settings)

      if engagements.any?
        raise Invalid, ["Engagements require a scheduled post"] unless scheduled_for

        attach_engagements(events, engagements)
      end
      request = prepare_slack(slack_amplification) if slack_amplification
      CalendarEvent.transaction do
        request&.save!
        events.each do |event|
          event.slack_amplification = request if request
          event.save!
        end
      end
      events.each { |event| Dispatcher.publish_now(event) } unless scheduled_for
      events.each(&:reload)
    end

    # The unsaved events this post would become. Raises Invalid when any of them
    # would be refused.
    def check(account_ids:, content:, time: Time.current, media_asset: nil, campaign: nil, versions: {}, link_settings: nil)
      accounts = find_accounts(account_ids)
      # None is saved yet, so the model cannot see the others in this request.
      raise Invalid, [XDuplicate::MESSAGE] if several_x_accounts?(accounts)

      shared = { content: content, replies: [], media_asset: media_asset }
      events = accounts.map do |account|
        build(account, shared.merge(versions.fetch(account.platform, {})), time, campaign, link_settings)
      end
      invalid = events.reject(&:valid?)
      raise(Invalid, invalid.flat_map { |event| problems_for(event) }) if invalid.any?

      check_links(events)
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

    # The post keeps the workspace default it was made under, so a later change
    # of default does not change a post already scheduled.
    def post_link_settings(given)
      { "shorten" => ShortLinks::Settings.new(@workspace).shorten_by_default? }.merge(ShortLinks::Plan.normalize(given))
    end

    # Olli won't put its name on a link Google lists as unsafe.
    def check_links(events)
      urls = events.flat_map do |event|
        ShortLinks::Plan.new(workspace: @workspace, platform: event.social_account.platform, link_settings: event.link_settings)
                        .shortened([event.content, *Array(event.thread_replies)])
      end
      unsafe = ShortLinks::WebRisk.unsafe(urls)
      raise Invalid, [ShortLinks::WebRisk.message(unsafe)] if unsafe.any?
    end

    def prepare_slack(options)
      raise Invalid, ["Amplification is not available in this workspace"] unless SlackAmplification.permitted?(@workspace, @user)

      message = options[:message].presence || SlackAmplification::DEFAULT_MESSAGE
      raise Invalid, ["Use a Slack message of at most 1500 characters"] unless message.is_a?(String) && message.size <= 1500
      raise Invalid, ["Include the links placeholder only once"] if message.scan("[links]").size > 1

      request = SlackAmplification.new(workspace: @workspace, user: @user, team_id: options[:team_id],
                                       channel_id: options[:channel_id], message: message)
      request.channel_service
      request
    end

    def attach_engagements(events, items)
      actors = find_accounts(items.pluck(:actor_id)).index_by(&:id)
      targets = events.index_by(&:social_account_id)
      seen = Set.new
      items.each do |item|
        event = targets[item[:target_id]]
        actor = actors[item[:actor_id]]
        kind = item[:kind]
        raise Invalid, ["Choose an eligible post and acting account"] unless event && actor

        delay = item[:delay_minutes].to_s
        body = item[:body].to_s.strip
        raise Invalid, ["Delay must be 0–1440 whole minutes"] unless delay.match?(/\A\d{1,4}\z/) && delay.to_i <= 1440

        limit = actor.platform == "twitter" ? 280 : 1250
        raise Invalid, ["Enter a comment"] if kind == "comment" && body.blank?
        raise Invalid, ["Unexpected or too long engagement text"] if body.size > limit || (kind == "like" && body.present?)
        raise Invalid, ["Duplicate engagement"] unless seen.add?([event.social_account_id, actor.external_id, kind])

        action = event.scheduled_engagements.build(actor: actor, actor_name: actor.name, kind: kind, body: body, delay_minutes: delay.to_i)
        raise Invalid, ["That action is not available for this post and account"] unless action.permitted?
      end
    end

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
    def build(account, version, time, campaign, link_settings = nil)
      content = version[:content]
      title = content.to_s.strip.presence&.truncate(100) || "#{PostRules::NAMES.fetch(account.platform)} post"
      CalendarEvent.new(
        workspace_id: @workspace.id, user: @user, social_account: account, content: content,
        title: account.platform == "youtube" ? version[:title] : title,
        youtube_options: version.slice(:visibility, :made_for_kids, :thumbnail_asset_id).stringify_keys,
        publishing_alt_text: version[:alt_text], thread_replies: version[:replies], scheduled_for: time, status: :scheduled,
        media_asset: version[:media_asset], campaign: campaign, link_settings: post_link_settings(link_settings)
      )
    end
  end
end
