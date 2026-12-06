# frozen_string_literal: true

module Social
  # The images and videos each network accepts.
  module MediaRules
    IMAGE_TYPES = {
      "linkedin" => %w[image/jpeg image/png image/gif],
      "twitter" => %w[image/jpeg image/png image/gif image/webp],
      "facebook" => %w[image/jpeg image/png image/gif],
      "instagram" => %w[image/jpeg], "threads" => %w[image/jpeg image/png], "bluesky" => %w[image/jpeg image/png image/webp]
    }.freeze

    MAX_IMAGE_BYTES = {
      "linkedin" => 10.megabytes, "twitter" => 5.megabytes,
      "facebook" => 10.megabytes, "instagram" => 8.megabytes, "threads" => 8.megabytes, "bluesky" => 1_000_000
    }.freeze

    # Duration and picture size are checked in the browser, which can read them.
    VIDEO_TYPES = {
      "linkedin" => %w[video/mp4],
      "twitter" => %w[video/mp4 video/quicktime],
      "facebook" => %w[video/mp4 video/quicktime],
      "instagram" => %w[video/mp4 video/quicktime], "youtube" => %w[video/mp4 video/quicktime]
    }.freeze

    # 500 MB is LinkedIn's limit, and the most this app sends to any network.
    MAX_VIDEO_BYTES = {
      "linkedin" => 500.megabytes, "twitter" => 500.megabytes,
      "facebook" => 500.megabytes, "instagram" => 300.megabytes, "youtube" => 500.megabytes
    }.freeze

    # LinkedIn refuses smaller videos.
    MIN_VIDEO_BYTES = { "linkedin" => 75.kilobytes }.freeze

    def self.video?(blob)
      blob&.content_type.to_s.start_with?("video/")
    end

    def self.errors(platform, asset)
      return ["The attached item has no uploaded file."] unless asset.file.attached?

      blob = asset.file.blob
      video?(blob) ? video_errors(platform, blob) : image_errors(platform, blob)
    end

    def self.image_errors(platform, blob)
      name = PostRules::NAMES.fetch(platform)
      problems = []
      return ["YouTube needs a video. The selected file is an image."] if platform == "youtube"

      allowed = IMAGE_TYPES.fetch(platform)
      problems << "#{name} accepts #{formats(allowed)} images only." unless allowed.include?(blob.content_type)
      problems << "#{name} images must be under #{MAX_IMAGE_BYTES.fetch(platform)} bytes." if blob.byte_size > MAX_IMAGE_BYTES.fetch(platform)
      problems
    end

    def self.video_errors(platform, blob)
      name = PostRules::NAMES.fetch(platform)
      problems = []
      return ["#{name} supports a single image, not a video."] if %w[threads bluesky].include?(platform)

      allowed = VIDEO_TYPES.fetch(platform)
      problems << "#{name} accepts #{formats(allowed)} videos only." unless allowed.include?(blob.content_type)
      if blob.byte_size > MAX_VIDEO_BYTES.fetch(platform)
        problems << "#{name} videos must be under #{MAX_VIDEO_BYTES.fetch(platform) / 1.megabyte} MB."
      end
      minimum = MIN_VIDEO_BYTES[platform]
      problems << "#{name} videos must be at least #{minimum / 1.kilobyte} KB." if minimum && blob.byte_size < minimum
      problems
    end

    def self.formats(types)
      types.map { |type| type == "video/quicktime" ? "MOV" : type.split("/").last.upcase }.join(", ")
    end
  end
end
