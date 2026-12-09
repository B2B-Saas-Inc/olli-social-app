# frozen_string_literal: true

class ReferrerClassifierService
  SOCIAL_DOMAINS = {
    "linkedin" => %w[linkedin.com lnkd.in],
    "twitter" => %w[twitter.com t.co x.com],
    "facebook" => %w[facebook.com fb.com fb.me m.facebook.com],
    "instagram" => %w[instagram.com instagr.am],
    "tiktok" => %w[tiktok.com],
    "threads" => %w[threads.net threads.com],
    "bluesky" => %w[bsky.app bsky.social],
    "youtube" => %w[youtube.com youtu.be],
    "snapchat" => %w[snapchat.com],
    "pinterest" => %w[pinterest.com pin.it]
  }.freeze

  SEARCH_DOMAINS = {
    "google" => %w[google.com google.co],
    "bing" => %w[bing.com],
    "yahoo" => %w[search.yahoo.com],
    "duckduckgo" => %w[duckduckgo.com]
  }.freeze

  # @param referrer [String, nil] the referrer URL
  # @return [String] source label: linkedin, twitter, facebook, instagram, tiktok, threads, bluesky, youtube,
  #   snapchat, pinterest, google, bing, yahoo, duckduckgo, direct, other
  def self.classify(referrer)
    return "direct" if referrer.blank?

    host = extract_host(referrer)
    return "direct" if host.blank?

    SOCIAL_DOMAINS.each do |source, domains|
      return source if domains.any? { |d| host_matches?(host, d) }
    end

    SEARCH_DOMAINS.each do |source, domains|
      return source if domains.any? { |d| host_matches?(host, d) }
    end

    "other"
  end

  def self.social?(source)
    SOCIAL_DOMAINS.key?(source)
  end

  def self.extract_host(url)
    URI.parse(url).host&.downcase
  rescue URI::InvalidURIError
    nil
  end
  private_class_method :extract_host

  def self.host_matches?(host, domain)
    host == domain || host.end_with?(".#{domain}")
  end
  private_class_method :host_matches?
end
