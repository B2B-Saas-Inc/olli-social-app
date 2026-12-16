# frozen_string_literal: true

module ShortLinks
  # A real short link made from Compose before a post is sent, so its writer can
  # open it and see where it goes. The post gets its own link when it is sent.
  # A test link's network is "test", which keeps it and its clicks out of the
  # click reports.
  class TestLink
    NETWORK = "test"
    # How many earlier test links of one destination are looked at for a match.
    REUSE = 20

    class Refused < StandardError; end

    # platform: the network the link is being tried for. account and campaign:
    # the post's, when chosen. link_settings: the post's own choices.
    def initialize(workspace:, user:, platform:, account: nil, campaign: nil, link_settings: nil)
      @workspace = workspace
      @platform = account&.platform || platform.to_s
      @event = CalendarEvent.new(workspace: workspace, user: user, social_account: account, campaign: campaign, platform: @platform)
      @link_settings = Plan.normalize(link_settings)
      @settings = Settings.new(workspace)
    end

    # The test link for url: an earlier one that goes to the same place, or a new one.
    def call(url)
      check!(url)
      existing(url) || create(url)
    end

    private

    def check!(url)
      raise Refused, "Short links aren't switched on." if @settings.host.blank?
      raise Refused, "Choose a network for the test link." unless Utm::NETWORKS.key?(@platform)
      raise Refused, "Olli can't shorten that link." unless Links.find(url).map(&:url) == [url] && Plan.refusal(url).nil?

      unsafe = WebRisk.unsafe([url])
      raise Refused, WebRisk.message(unsafe) if unsafe.any?
    end

    def existing(url)
      ShortLink.enabled.where(workspace_id: @workspace.id, network: NETWORK, host: @settings.host, destination_url: url)
               .order(created_at: :desc).limit(REUSE).find { |link| link.target_url == target(url, link.id) }
    end

    # Where the link goes: as the post's link would, with "test" for the post id.
    def target(url, id)
      utm = PostUtm.effective(@settings.utm, @link_settings["utm"])
      Utm.tag(url, utm, Utm.values_for(@event).merge("post_id" => NETWORK, "link_id" => id))
    end

    def create(url)
      id = SecureRandom.uuid
      domain = @settings.domain if @settings.host != Config.default_host
      attempts = 0
      begin
        attempts += 1
        ShortLink.create!(id: id, workspace_id: @workspace.id, short_link_domain: domain, host: @settings.host,
                          code: Codes.generate, destination_url: url, network: NETWORK, target_url: target(url, id))
      rescue ActiveRecord::RecordNotUnique
        retry if attempts < Rewriter::MAX_ATTEMPTS
        raise
      end
    end
  end
end
