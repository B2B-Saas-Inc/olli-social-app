# frozen_string_literal: true

module Social
  # What each network accepts, checked when a post is scheduled so that it does
  # not fail hours later.
  module PostRules
    TEXT_LIMITS = { "linkedin" => 3000, "twitter" => 280, "facebook" => 63_206, "instagram" => 2200 }.freeze

    IMAGE_TYPES = {
      "linkedin" => %w[image/jpeg image/png image/gif],
      "twitter" => %w[image/jpeg image/png image/gif image/webp],
      "facebook" => %w[image/jpeg image/png image/gif],
      "instagram" => %w[image/jpeg]
    }.freeze

    MAX_IMAGE_BYTES = {
      "linkedin" => 10.megabytes, "twitter" => 5.megabytes,
      "facebook" => 10.megabytes, "instagram" => 8.megabytes
    }.freeze

    NAMES = { "linkedin" => "LinkedIn", "twitter" => "X", "facebook" => "Facebook", "instagram" => "Instagram" }.freeze

    # Code point ranges X counts as one character. Everything else counts as two.
    TWITTER_NARROW = [0..4351, 8192..8205, 8208..8223, 8242..8247].freeze
    TWITTER_URL_LENGTH = 23
    URL_PATTERN = %r{https?://\S+}

    def self.errors(platform, content, media_asset)
      name = NAMES.fetch(platform)
      text = content.to_s
      problems = []

      if platform == "instagram"
        problems << "Instagram posts need a JPEG image." unless media_asset
      elsif text.strip.empty?
        problems << "#{name} posts need some text."
      end

      length = length_for(platform, text)
      limit = TEXT_LIMITS.fetch(platform)
      problems << "#{name} allows #{limit} characters; this post has #{length}." if length > limit

      problems.concat(media_errors(platform, media_asset)) if media_asset
      problems
    end

    def self.length_for(platform, text)
      return text.length unless platform == "twitter"

      urls = text.scan(URL_PATTERN).size
      text.gsub(URL_PATTERN, "").each_grapheme_cluster.sum { |cluster| twitter_weight(cluster) } +
        (urls * TWITTER_URL_LENGTH)
    end

    def self.twitter_weight(cluster)
      return 2 if cluster.match?(/\p{Extended_Pictographic}/) && cluster.ord > 8247

      cluster.each_codepoint.sum { |point| TWITTER_NARROW.any? { |range| range.cover?(point) } ? 1 : 2 }
    end

    def self.media_errors(platform, asset)
      name = NAMES.fetch(platform)
      return ["The attached item has no uploaded file."] unless asset.file.attached?

      blob = asset.file.blob
      problems = []
      unless IMAGE_TYPES.fetch(platform).include?(blob.content_type)
        allowed = IMAGE_TYPES.fetch(platform).map { |type| type.split("/").last.upcase }.join(", ")
        problems << "#{name} accepts #{allowed} images only."
      end
      if blob.byte_size > MAX_IMAGE_BYTES.fetch(platform)
        problems << "#{name} images must be under #{MAX_IMAGE_BYTES.fetch(platform) / 1.megabyte} MB."
      end
      problems
    end
  end
end
