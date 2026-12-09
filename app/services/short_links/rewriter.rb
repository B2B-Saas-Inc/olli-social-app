# frozen_string_literal: true

module ShortLinks
  # Turns the links in a post into short links just before it is sent. A post
  # sent again (a retry, a half-sent X thread) reuses the links it already has,
  # so the same codes go out.
  class Rewriter
    Result = Struct.new(:content, :replies, keyword_init: true)

    class UnsafeLinkError < Social::PublishError; end

    MAX_ATTEMPTS = 5

    def initialize(event)
      @event = event
      @platform = event.social_account&.platform || event.platform
      @plan = Plan.new(workspace: event.workspace, platform: @platform, link_settings: event.link_settings)
    end

    def call
      content = @event.content.to_s
      replies = Array(@event.thread_replies).map(&:to_s)
      return Result.new(content: content, replies: replies) unless @plan.active?

      urls = @plan.shortened([content, *replies])
      return Result.new(content: content, replies: replies) if urls.empty?

      unsafe = WebRisk.unsafe(urls)
      raise UnsafeLinkError, WebRisk.message(unsafe) if unsafe.any?

      links = urls.index_with { |url| link_for(url).url }
      Result.new(content: Links.replace(content) { |url| links[url] },
                 replies: replies.map { |reply| Links.replace(reply) { |url| links[url] } })
    end

    private

    def existing
      @existing ||= @event.id ? ShortLink.where(calendar_event_id: @event.id).index_by(&:destination_url) : {}
    end

    def utm
      @utm ||= PostUtm.effective(Settings.new(@event.workspace).utm, @event.link_settings.to_h["utm"])
    end

    def link_for(url)
      existing[url] || create(url)
    end

    def create(url)
      domain = Settings.new(@event.workspace).domain if @plan.host != Config.default_host
      # The id is chosen here so that {link_id} can go into the link's own UTM values.
      id = SecureRandom.uuid
      target = Utm.tag(url, utm, Utm.values_for(@event).merge("link_id" => id))
      attempts = 0
      begin
        attempts += 1
        ShortLink.create!(id: id, workspace_id: @event.workspace_id, calendar_event_id: @event.id, short_link_domain: domain,
                          host: @plan.host, code: Codes.generate, destination_url: url, network: Utm::NETWORKS.fetch(@platform),
                          target_url: target)
      rescue ActiveRecord::RecordNotUnique
        retry if attempts < MAX_ATTEMPTS
        raise
      end
    end
  end
end
