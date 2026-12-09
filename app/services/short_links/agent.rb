# frozen_string_literal: true

module ShortLinks
  # What a browser's user agent says about the visitor: whether it is a robot
  # and what kind of device it is. Shared by redirects and Link in bio pages.
  module Agent
    # Link checkers, preview fetchers and crawlers. They still get what they ask
    # for (so preview cards show the destination page), but their visits are marked.
    BOTS = %r{bot\b|bot/|crawl|spider|slurp|facebookexternalhit|facebot|embedly|preview|whatsapp|telegram|slack|discord|skype|
            vkshare|pinterest|bitly|curl|wget|python|okhttp|go-http|java/|headless|lighthouse|monitor|scan|fetch}xi
    PREFETCH_HEADERS = %w[HTTP_SEC_PURPOSE HTTP_PURPOSE X_MOZ HTTP_X_MOZ].freeze

    def self.bot?(agent)
      agent = agent.to_s
      agent.empty? || BOTS.match?(agent)
    end

    # A browser getting a page ahead of the visitor asking for it.
    def self.prefetch?(env)
      PREFETCH_HEADERS.any? { |name| env[name].to_s.match?(/prefetch|prerender|preview/i) }
    end

    def self.device(agent)
      agent = agent.to_s
      return "tablet" if agent.match?(/iPad|Tablet|PlayBook|Silk/i) || (agent.include?("Android") && agent.exclude?("Mobile"))
      return "mobile" if agent.match?(/Mobi|iPhone|iPod|Android|Windows Phone/i)
      return "desktop" if agent.match?(/Windows|Macintosh|X11|CrOS|Linux/i)

      "other"
    end
  end
end
