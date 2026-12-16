# frozen_string_literal: true

module ShortLinks
  # The short link a post will use, made while the post is still being written so
  # previews and drafts can show it and its writer can open it. Until a post
  # takes it, its network is "preview", which keeps it and its clicks out of the
  # click reports, and it reads "preview" where the post's id and date will go.
  class PreviewLink
    NETWORK = "preview"
    # How many free links to one destination are looked at for a match.
    REUSE = 20

    class Refused < StandardError; end

    # What the UTM fields read from a post. Not a CalendarEvent: building one
    # would add it to its account's events, where saving the account would keep it.
    Post = Struct.new(:workspace, :user, :social_account, :campaign, :platform, keyword_init: true) do
      def id = nil
      def campaign_id = campaign&.id
    end

    # platform: the network the post is for. account and campaign: the post's,
    # when chosen. link_settings: the post's own choices.
    def initialize(workspace:, user:, platform:, account: nil, campaign: nil, link_settings: nil)
      @workspace = workspace
      @platform = account&.platform || platform.to_s
      @post = Post.new(workspace: workspace, user: user, social_account: account, campaign: campaign, platform: @platform)
      @link_settings = Plan.normalize(link_settings)
      @settings = Settings.new(workspace)
    end

    # The link to show for url: a free one that goes to the same place, or a new one.
    def call(url)
      check!(url)
      free(url) || create(url)
    end

    # Gives the post the link its previews showed for url, or nil when there is
    # none. Two posts taking the same one at once get one winner.
    def claim(url, event_id)
      link = free(url)
      return unless link

      taken = ShortLink.where(id: link.id, calendar_event_id: nil).update_all(calendar_event_id: event_id, updated_at: Time.current)
      link.reload if taken == 1
    end

    private

    def check!(url)
      raise Refused, "Short links aren't switched on." if @settings.host.blank?
      raise Refused, "Choose a network for the link." unless Utm::NETWORKS.key?(@platform)
      raise Refused, "Olli can't shorten that link." unless Links.find(url).map(&:url) == [url] && Plan.refusal(url).nil?

      unsafe = WebRisk.unsafe([url])
      raise Refused, WebRisk.message(unsafe) if unsafe.any?
    end

    def free(url)
      ShortLink.enabled.where(workspace_id: @workspace.id, calendar_event_id: nil, network: NETWORK, host: @settings.host,
                              destination_url: url)
               .order(created_at: :desc).limit(REUSE).find { |link| link.target_url == target(url, link.id) }
    end

    def target(url, id)
      utm = PostUtm.effective(@settings.utm, @link_settings["utm"])
      values = Utm.values_for(@post).merge("post_id" => NETWORK, "publish_date" => NETWORK, "link_id" => id)
      Utm.tag(url, utm, values)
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
