# frozen_string_literal: true

module Social
  # What each network accepts, checked when a post is scheduled so that it does
  # not fail hours later.
  module PostRules
    TEXT_LIMITS = { "linkedin" => 3000, "twitter" => 280, "facebook" => 63_206, "instagram" => 2200, "threads" => 500, "bluesky" => 300,
                    "youtube" => 5000 }.freeze

    # Replies under the first post of an X thread.
    MAX_THREAD_REPLIES = 24
    INSTAGRAM_MAX_HASHTAGS = 30

    NAMES = { "linkedin" => "LinkedIn", "twitter" => "X", "facebook" => "Facebook", "instagram" => "Instagram", "threads" => "Threads",
              "bluesky" => "Bluesky", "youtube" => "YouTube" }.freeze

    # Code point ranges X counts as one character. Everything else counts as two.
    TWITTER_NARROW = [0..4351, 8192..8205, 8208..8223, 8242..8247].freeze
    TWITTER_URL_LENGTH = 23
    URL_PATTERN = %r{https?://\S+}

    # content and replies are checked as the network receives them: each tag
    # written out (Mentions::Renderer), so workspace names whose tags count; each
    # link that will be shortened at its short length (ShortLinks::Plan); and on a
    # plan that signs its posts, with Signoff::TEXT at the end.
    # media: the post's files in order (or one file, or nil).
    # link_settings: the post's own choice, or nil for the workspace default.
    def self.errors(platform, content, media, replies: [], workspace: nil, link_settings: nil)
      media = Array(media).compact
      links = ::ShortLinks::Plan.new(workspace: workspace, platform: platform, link_settings: link_settings)
      text = ::Mentions::Renderer.text(workspace, links.counted_text(content), platform)
      replies = Array(replies).map { |reply| ::Mentions::Renderer.text(workspace, links.counted_text(reply), platform) }
      problems = errors_for_text(platform, text, media, replies)
      signed = workspace ? Signoff.apply(text, workspace) : text
      return problems if signed == text

      # Only the line can add a problem: a length the text alone already breaks.
      more = errors_for_text(platform, signed, media, replies).size > problems.size
      more ? problems + [Signoff.too_long_message(platform)] : problems
    end

    def self.errors_for_text(platform, text, media, replies)
      name = NAMES.fetch(platform)
      problems = []
      media_asset = media.first

      if platform == "youtube"
        problems << "YouTube needs a video." unless media_asset
      elsif platform == "instagram"
        problems << "Instagram posts need a JPEG image or a video." unless media_asset
        problems.concat(hashtag_errors(text))
      elsif text.strip.empty? && !(%w[threads bluesky].include?(platform) && media_asset)
        problems << "#{name} posts need some text."
      end

      length = length_for(platform, text)
      limit = TEXT_LIMITS.fetch(platform)
      problems << "#{name} allows #{limit} characters; this post has #{length}." if length > limit

      problems << "Bluesky allows 3,000 UTF-8 bytes per post." if platform == "bluesky" && text.bytesize > 3000
      problems.concat(thread_errors(platform, replies))
      problems.concat(MediaRules.list_errors(platform, media))
      problems
    end

    def self.thread_errors(platform, replies)
      return [] if replies.blank?
      return ["#{NAMES.fetch(platform)} does not support reply threads."] unless platform == "twitter"
      return ["A thread holds at most #{MAX_THREAD_REPLIES} replies."] if replies.size > MAX_THREAD_REPLIES

      limit = TEXT_LIMITS.fetch(platform)
      replies.each.with_index(1).filter_map do |reply, number|
        next "X reply #{number} is empty." if reply.to_s.strip.empty?

        length = length_for(platform, reply.to_s)
        "X reply #{number} allows #{limit} characters; it has #{length}." if length > limit
      end
    end

    def self.hashtag_errors(text)
      count = text.scan(/(?<![[:word:]])#[[:word:]]+/).size
      return [] if count <= INSTAGRAM_MAX_HASHTAGS

      ["Instagram allows #{INSTAGRAM_MAX_HASHTAGS} hashtags; this post has #{count}."]
    end

    def self.length_for(platform, text)
      return text.each_grapheme_cluster.count if platform == "bluesky"

      return text.length unless platform == "twitter"

      urls = text.scan(URL_PATTERN).size
      text.gsub(URL_PATTERN, "").each_grapheme_cluster.sum { |cluster| twitter_weight(cluster) } +
        (urls * TWITTER_URL_LENGTH)
    end

    def self.twitter_weight(cluster)
      return 2 if cluster.match?(/\p{Extended_Pictographic}/) && cluster.ord > 8247

      cluster.each_codepoint.sum { |point| TWITTER_NARROW.any? { |range| range.cover?(point) } ? 1 : 2 }
    end
  end
end
