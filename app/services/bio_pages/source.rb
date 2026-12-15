# frozen_string_literal: true

module BioPages
  # Where a visit to a Link in bio page came from. In-app browsers on Instagram
  # and TikTok often send no referrer, so the page URL can carry a tag
  # (?s=ig) and the browser's user agent is read too.
  module Source
    KEYS = %w[instagram tiktok x linkedin facebook threads bluesky youtube snapchat pinterest
              google bing duckduckgo yahoo other direct].freeze
    TAGS = { "ig" => "instagram", "tt" => "tiktok", "tw" => "x", "twitter" => "x", "li" => "linkedin",
             "fb" => "facebook", "th" => "threads", "bs" => "bluesky", "yt" => "youtube", "sc" => "snapchat",
             "pin" => "pinterest" }.freeze
    COMPANIES = { "instagram" => "meta", "facebook" => "meta", "threads" => "meta", "youtube" => "google",
                  "google" => "google" }.freeze
    IN_APP = { "instagram" => /Instagram/, "facebook" => /FBAN|FBAV|FB_IAB/, "tiktok" => /musical_ly|BytedanceWebview|TikTok/,
               "linkedin" => /LinkedInApp/, "snapchat" => /Snapchat/, "pinterest" => /Pinterest/ }.freeze
    CLASSIFIER = { "twitter" => "x" }.freeze

    Result = Struct.new(:source, :in_app, :referrer_host, :utm_source, :utm_medium, :utm_campaign, keyword_init: true)

    # A source tag (?s=) as a source key, or nil when it isn't one we know.
    def self.known(value)
      tag = value.to_s.strip.downcase.first(30)
      return if tag.empty?

      tag = TAGS.fetch(tag, tag)
      tag if KEYS.include?(tag) && %w[direct other].exclude?(tag)
    end

    def self.company(source)
      COMPANIES.fetch(source.to_s, source.to_s)
    end

    def self.in_app(agent)
      IN_APP.find { |_, pattern| pattern.match?(agent.to_s) }&.first
    end

    def self.referrer_host(referrer)
      host = URI.parse(referrer.to_s).host
      host.downcase.delete_prefix("www.").first(255) if host
    rescue URI::InvalidURIError
      nil
    end

    def self.resolve(query:, agent:, referrer:)
      app = in_app(agent)
      host = referrer_host(referrer)
      classified = CLASSIFIER.fetch(ReferrerClassifierService.classify(referrer), ReferrerClassifierService.classify(referrer))
      source = known(query["s"]) || known(query["utm_source"]) || app || (classified unless classified == "direct") || "direct"
      Result.new(source: source, in_app: app, referrer_host: host,
                 utm_source: clean(query["utm_source"]), utm_medium: clean(query["utm_medium"]),
                 utm_campaign: clean(query["utm_campaign"]))
    end

    def self.clean(value)
      value.to_s.strip.first(100).presence
    end
  end
end
