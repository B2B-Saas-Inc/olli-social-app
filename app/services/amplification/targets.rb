# frozen_string_literal: true

module Amplification
  # The id a network's API needs to act on a post, from what Olli stored for it.
  module Targets
    LINKEDIN_URN = /urn:li:(?:activity|share|ugcPost):\d+/
    REDDIT_POST = %r{\Ahttps://(?:\w+\.)?reddit\.com/(?:(?:r|user)/[^/]+/)?comments/([a-z0-9]+)}
    X_STATUS = %r{\Ahttps://(?:www\.)?(?:twitter|x)\.com/[^/]+/status/(\d+)}

    # Nil when nothing stored names the post in a form its API takes.
    def self.post_id(platform, id, url)
      id = id.to_s.strip
      case platform
      when "linkedin"
        return id if id.match?(/\A#{LINKEDIN_URN}\z/o)
        return "urn:li:activity:#{id}" if id.match?(/\A\d+\z/)

        url.to_s[LINKEDIN_URN]
      when "twitter"
        id.match?(/\A\d+\z/) ? id : url.to_s[X_STATUS, 1]
      # A Threads link names a shortcode, which the API cannot look up; only a
      # post Olli published has its media id.
      when "threads" then id if id.match?(/\A\d+\z/)
      when "reddit" then id.match?(/\A[a-z0-9]+\z/) ? id : url.to_s[REDDIT_POST, 1]
      when "bluesky"
        return id if ::Bluesky::Posts::AT_URI.match?(id)

        # Resolved to an at:// address when someone acts on it.
        url if ::Bluesky::Posts::WEB_URL.match?(url.to_s)
      end
    end
  end
end
