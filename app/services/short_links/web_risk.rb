# frozen_string_literal: true

module ShortLinks
  # Asks Google Cloud Web Risk whether a destination is known to be unsafe
  # before Olli puts its name on it. Safe Browsing's own API is for
  # non-commercial use only, so this uses Web Risk's Lookup API.
  #
  # Without WEB_RISK_API_KEY, or when Google does not answer, the check passes:
  # a slow or missing lookup never stops a post.
  module WebRisk
    ENDPOINT = "https://webrisk.googleapis.com/v1/uris:search"
    THREAT_TYPES = %w[MALWARE SOCIAL_ENGINEERING UNWANTED_SOFTWARE].freeze
    SAFE_FOR = 30.minutes
    MAX_UNSAFE_FOR = 1.day
    TIMEOUT = 3

    def self.configured?
      ENV["WEB_RISK_API_KEY"].present?
    end

    # The links in urls that Web Risk lists as unsafe.
    def self.unsafe(urls)
      return [] unless configured?

      Array(urls).uniq.select { |url| unsafe?(url) }
    end

    def self.unsafe?(url)
      key = "short_links:web_risk:#{Digest::SHA256.hexdigest(url)}"
      cached = Rails.cache.read(key)
      return cached == "unsafe" unless cached.nil?

      verdict, expires_in = lookup(url)
      Rails.cache.write(key, verdict, expires_in: expires_in) if verdict
      verdict == "unsafe"
    end

    # ["unsafe" | "safe", how long to remember it], or nil when unknown.
    def self.lookup(url)
      query = URI.encode_www_form([["uri", url], *THREAT_TYPES.map { |type| ["threatTypes", type] }, ["key", ENV.fetch("WEB_RISK_API_KEY")]])
      response = Social::Http.connection(timeout: TIMEOUT).get("#{ENDPOINT}?#{query}")
      threat = Social::Http.parse(response)["threat"]
      return ["safe", SAFE_FOR] if threat.blank?

      expires = Time.zone.parse(threat["expireTime"].to_s) if threat["expireTime"]
      ["unsafe", (expires ? (expires - Time.current).clamp(1, MAX_UNSAFE_FOR.to_i) : MAX_UNSAFE_FOR.to_i).seconds]
    rescue Faraday::Error, JSON::ParserError, ArgumentError => e
      Rails.logger.warn("[ShortLinks::WebRisk] lookup failed: #{e.class}")
      nil
    end

    def self.message(urls)
      hosts = urls.map { |url| host_of(url) }.uniq
      "Google Web Risk lists #{hosts.to_sentence} as unsafe, so Olli won't shorten #{urls.one? ? "that link" : "those links"}. " \
        "Remove #{urls.one? ? "it" : "them"} or turn off shortening for #{urls.one? ? "it" : "them"}."
    end

    def self.host_of(url)
      URI.parse(url).host || url
    rescue URI::InvalidURIError
      url
    end
  end
end
