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
    # Checked 2026-12-20 against each network's API docs:
    # - Bluesky: app.bsky.embed.video accepts video/mp4 only, up to 300 MB.
    # - Threads: MP4 or MOV, up to 1 GB, 5 minutes, 1920 pixels wide. Olli sends
    #   at most 500 MB, as to every network.
    VIDEO_TYPES = {
      "linkedin" => %w[video/mp4],
      "twitter" => %w[video/mp4 video/quicktime],
      "facebook" => %w[video/mp4 video/quicktime],
      "instagram" => %w[video/mp4 video/quicktime], "youtube" => %w[video/mp4 video/quicktime],
      "threads" => %w[video/mp4 video/quicktime], "bluesky" => %w[video/mp4]
    }.freeze

    # 500 MB is LinkedIn's limit, and the most this app sends to any network.
    MAX_VIDEO_BYTES = {
      "linkedin" => 500.megabytes, "twitter" => 500.megabytes,
      "facebook" => 500.megabytes, "instagram" => 300.megabytes, "youtube" => 500.megabytes,
      "threads" => 500.megabytes, "bluesky" => 300.megabytes
    }.freeze

    # LinkedIn refuses smaller videos.
    MIN_VIDEO_BYTES = { "linkedin" => 75.kilobytes }.freeze

    # How many images one post can carry, from each network's API docs (checked
    # 2026-12-10). Several images go out as a carousel on Instagram and Threads,
    # a multi-image post on LinkedIn, a multi-photo post on Facebook, and an image
    # set on X and Bluesky. A video always goes alone.
    # - Instagram: carousel children "up to 20"; images are cropped to the first one's shape.
    # - Threads: carousels of 2 to 20 items.
    # - LinkedIn: MultiImage "minimum of 2 images and maximum of 20 images".
    # - X: "up to 20 photos, 1 animated GIF, or 1 video".
    # - Bluesky: app.bsky.embed.images holds at most 4.
    # - Facebook: Meta documents no limit for attached_media; 10 is Olli's own cap.
    MAX_IMAGES = {
      "linkedin" => 20, "twitter" => 20, "facebook" => 10, "instagram" => 20, "threads" => 20, "bluesky" => 4, "youtube" => 0
    }.freeze

    # The most images Olli keeps on one post, whatever the network.
    MAX_ITEMS = MAX_IMAGES.values.max

    # The longest image description each network takes. YouTube takes none.
    # Instagram, Threads and X: 1,000 characters. LinkedIn: 4,086. Bluesky sets
    # no limit, nor does Facebook's alt_text_custom; Olli keeps them to 1,000.
    MAX_ALT_TEXT = 1000
    ALT_TEXT_PLATFORMS = %w[linkedin twitter facebook instagram threads bluesky].freeze

    def self.video?(blob)
      blob&.content_type.to_s.start_with?("video/")
    end

    def self.errors(platform, asset)
      return [missing_file_error(asset)] unless asset.file.attached?

      blob = asset.file.blob
      video?(blob) ? video_errors(platform, blob) : image_errors(platform, blob)
    end

    # An asset made from a link is filled in in the background; say which state it is in.
    def self.missing_file_error(asset)
      return "The attached item has no uploaded file." if asset.source_url.blank?

      case asset.preview_status
      when "pending" then "The video is still being fetched from its link. Try again in a few minutes."
      when "failed" then "The video could not be fetched from its link. Upload the file instead."
      else "The attached item has no uploaded file."
      end
    end

    # The problems with one post's files, in order, for one network.
    def self.list_errors(platform, assets)
      assets = Array(assets).compact
      return [] if assets.empty?
      return errors(platform, assets.first) if assets.one?

      name = PostRules::NAMES.fetch(platform)
      problems = []
      return ["YouTube takes one video, not several files."] if platform == "youtube"

      problems << "A video goes alone. Post several images, or one video." if assets.any? { |asset| asset.file.attached? && video?(asset.file.blob) }
      limit = MAX_IMAGES.fetch(platform)
      problems << "#{name} takes up to #{limit} images in one post; this post has #{assets.size}." if assets.size > limit
      assets.each.with_index(1) do |asset, number|
        errors(platform, asset).each { |problem| problems << "Image #{number}: #{problem}" }
      end
      problems.uniq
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
