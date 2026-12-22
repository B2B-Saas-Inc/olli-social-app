# frozen_string_literal: true

module PostImports
  # Tracks a Reddit post a member chose in the browser extension. Reddit gives
  # Olli no API access, so there is no account behind the post: the member says
  # which workspace it belongs to and whether they posted it as themselves or
  # for the company, and the numbers are the ones Reddit's Post Insights page
  # showed them.
  #
  # The post becomes an imported calendar event, like any post made outside
  # Olli, so analytics, the Feed and amplification read it the same way.
  # Adding the same post again brings its numbers up to date.
  class RedditPost
    class Invalid < StandardError; end
    class Forbidden < StandardError; end

    PLATFORM = "reddit"
    HOSTS = %w[reddit.com www.reddit.com old.reddit.com new.reddit.com sh.reddit.com].freeze
    PATH = %r{\A(?:/(r|user)/([A-Za-z0-9_-]{1,50}))?/comments/([a-z0-9]{1,13})(?:/([^/]*))?(?:/|\z)}
    IMAGE_HOSTS = /(\A|\.)(redd\.it|redditmedia\.com)\z/
    # Post Insights' names => the names every network's numbers are kept under.
    COUNTS = { "views" => "views", "upvotes" => "likes", "comments" => "comments", "shares" => "shares",
               "reposts" => "reposts", "awards" => "awards" }.freeze
    # Analytics adds these up as Postgres integers.
    MAX_COUNT = 2_147_483_647
    MAX_COUNTRIES = 10
    BODY_LIMIT = 10_000

    Address = Data.define(:id, :community, :url)
    Result = Data.define(:event, :created, :feed_item, :amplification_post)

    # @return [Address, nil] nil when the address is not a Reddit post
    def self.address(url)
      uri = URI.parse(url.to_s.strip)
      return unless uri.is_a?(URI::HTTPS) && HOSTS.include?(uri.host.to_s.downcase)

      kind, name, id, slug = uri.path.to_s.match(PATH)&.captures
      return unless id

      base = kind ? "/#{kind}/#{name}" : ""
      community = "#{kind == "r" ? "r" : "u"}/#{name}" if kind
      Address.new(id: id, community: community,
                  url: "https://www.reddit.com#{base}/comments/#{id}/#{"#{slug}/" if slug.present?}")
    rescue URI::Error
      nil
    end

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # What this member may do with a post here, and whether it is already added.
    def options(url)
      event = find(self.class.address(url)&.id)
      { can_add_company: admin?, feed: module_on?("feed"), can_amplify: can_amplify?,
        existing: event && { author_type: event.author_type, owner: event.user.display_name.presence || event.user.full_name,
                             can_update: may_update?(event), synced_at: event.post_metrics["synced_at"],
                             amplified: amplification_for(event).present? } }
    end

    # @param author_type [String] "personal" or "organization"
    # @param metrics [Hash] Post Insights' numbers; one that is left out keeps its last reading
    def call(url:, author_type:, title: nil, body: nil, published_at: nil, image_url: nil, metrics: {}, amplify: false)
      address = self.class.address(url) || raise(Invalid, "Open a Reddit post and try again.")
      raise Invalid, "Choose a personal or company profile." unless CalendarEvent::AUTHOR_TYPES.include?(author_type)

      event, created = save(address, author_type: author_type, title: title, body: body, published_at: published_at,
                                     numbers: numbers(metrics))
      feed_item = add_to_feed(event, image_url)
      amplification_post = amplification_for(event) || (submit(event) if amplify && can_amplify?)
      Amplification::Metrics.new(@workspace).call
      Agents::Events.emit("metrics_synced", workspace_id: @workspace.id)

      Result.new(event: event, created: created, feed_item: feed_item, amplification_post: amplification_post)
    end

    private

    def save(address, author_type:, title:, body:, published_at:, numbers:)
      attempts ||= 0
      event = find(address.id)
      check_access!(event, author_type)
      created = event.nil?
      event ||= @workspace.calendar_events.new(platform: PLATFORM, external_post_id: address.id, user: @user,
                                               status: :published, imported_at: Time.current)
      event.assign_attributes(author_type: author_type, external_post_url: address.url, **text(event, title, body, address),
                              **date(event, published_at), post_metrics: event.post_metrics.to_h.merge(numbers))
      event.save!
      [event, created]
    rescue ActiveRecord::RecordNotUnique
      # The same post was added at the same moment; this one updates it.
      raise if (attempts += 1) > 1

      retry
    end

    # The rule for company accounts: admins act for the company. A member whose
    # post an admin moved to the company can still bring its numbers up to date.
    def check_access!(event, author_type)
      return if admin?

      if event && event.user_id != @user.id
        raise Forbidden, "#{event.user.display_name.presence || "Someone else"} already added this post. They or an admin can update it."
      end
      raise Forbidden, "Only workspace admins can add a company post." if author_type == "organization" && event&.author_type != "organization"
      raise Forbidden, "Only workspace admins can move a company post to a person." if event && event.author_type != author_type
    end

    def find(id)
      return if id.blank?

      @workspace.calendar_events.where.not(imported_at: nil).find_by(platform: PLATFORM, external_post_id: id)
    end

    def text(event, title, body, address)
      title = title.to_s.squish.presence
      return {} if title.nil? && event.persisted?

      title ||= "Reddit post#{" in #{address.community}" if address.community}"
      body = body.to_s.strip.presence
      { title: title.truncate(200, separator: " "), content: [title, body].compact.join("\n\n").first(BODY_LIMIT) }
    end

    # Analytics files a post under the day it went out. The day it was added
    # stands in when Reddit's page did not say.
    def date(event, published_at)
      at = Time.zone.parse(published_at.to_s)
      at = nil if at && (at.future? || at.year < 2005)
      return {} if at.nil? && event.persisted?

      at ||= Time.current
      { scheduled_for: at, published_at: at }
    rescue ArgumentError
      event.persisted? ? {} : { scheduled_for: Time.current, published_at: Time.current }
    end

    def numbers(metrics)
      metrics = metrics.to_h.stringify_keys
      found = COUNTS.each_with_object({}) do |(name, key), counts|
        value = whole(metrics[name], MAX_COUNT)
        counts[key] = value if value
      end
      ratio = whole(metrics["upvote_ratio"], 100)
      found["upvote_ratio"] = ratio if ratio
      countries = countries(metrics["top_countries"])
      found["top_countries"] = countries if countries.any?
      raise Invalid, "No numbers could be read for this post. Reload the page and try again." if found.empty?

      found.merge("synced_at" => Time.current.utc.iso8601)
    end

    def whole(value, limit)
      number = Integer(value.to_s, 10, exception: false)
      number if number&.between?(0, limit)
    end

    def countries(list)
      Array(list).first(MAX_COUNTRIES).filter_map do |entry|
        entry = entry.to_h.stringify_keys
        name = entry["name"].to_s.squish.first(60)
        percent = Float(entry["percent"].to_s, exception: false)
        { "name" => name, "percent" => percent.round(1) } if name.present? && percent&.between?(0, 100)
      end
    end

    def add_to_feed(event, image_url)
      return unless module_on?("feed")

      Feed::Items.new(workspace: @workspace, user: @user).sync_post!(event, image_url: reddit_image(image_url))
      @workspace.feed_items.where(source_type: %w[company_post member_post]).find_by(source_id: event.id)
    end

    def reddit_image(url)
      uri = URI.parse(url.to_s)
      url.to_s if uri.is_a?(URI::HTTPS) && uri.host.to_s.match?(IMAGE_HOSTS) && url.to_s.length <= 2048
    rescue URI::Error
      nil
    end

    def amplification_for(event)
      @workspace.amplification_posts.find_by(platform: PLATFORM, original_post_id: event.external_post_id)
    end

    def submit(event)
      AmplificationService.new(@user, @workspace).submit_for_amplification(
        platform: PLATFORM, original_post_id: event.external_post_id, post_url: event.external_post_url,
        content_preview: event.content.to_s.truncate(500)
      )[:post]
    end

    def may_update?(event) = admin? || event.user_id == @user.id

    def admin?
      return @admin if defined?(@admin)

      @admin = FeedItemPolicy.new(@user, FeedItem.new(workspace: @workspace)).approve?
    end

    def can_amplify?
      module_on?("amplify") && AmplificationPostPolicy.new(@user, AmplificationPost.new(workspace: @workspace)).create? == true
    end

    def module_on?(name)
      @flags ||= FeatureFlagService.flags_for(workspace: @workspace, user: @user)
      @flags[name] == true
    end
  end
end
