# frozen_string_literal: true

module Assets
  # Which size of a video or image one network gets. src/lib/mediaSizes.ts
  # makes the same choice in Compose; keep the two in step.
  module SizeChoice
    # The shape each network shows videos best in, as width / height.
    TARGET_RATIOS = {
      "instagram" => 9.0 / 16, "youtube" => 16.0 / 9, "twitter" => 16.0 / 9,
      "linkedin" => 1.0, "facebook" => 1.0
    }.freeze

    # The same for a picture in the feed. Instagram takes images from 4:5 to
    # 1.91:1 only, so its 9:16 is for videos (Reels) alone.
    IMAGE_TARGET_RATIOS = {
      "instagram" => 4.0 / 5, "facebook" => 4.0 / 5, "threads" => 4.0 / 5, "twitter" => 16.0 / 9,
      "linkedin" => 1.0, "bluesky" => 1.0
    }.freeze

    module_function

    # The size to send: the one asked for when it belongs to this video, else
    # the best fit when fit is on, else the asset given.
    def pick(platform, asset, size_id: nil, fit: true)
      group = asset.group
      return asset if group.one?

      chosen = size_id.present? && group.find { |member| member.id == size_id }
      return chosen if chosen
      return asset unless fit

      best_fit(platform, group) || asset
    end

    # The size whose shape is nearest the network's, the larger on a tie. Nil
    # when the network has no preferred shape or no size has been measured.
    def best_fit(platform, sizes)
      ratios = sizes.first&.asset_type_image? ? IMAGE_TARGET_RATIOS : TARGET_RATIOS
      target = ratios[platform.to_s] or return
      measured = sizes.select { |size| size.dimensions[:width].to_i.positive? && size.dimensions[:height].to_i.positive? }
      measured.min_by do |size|
        width, height = size.dimensions.values_at(:width, :height)
        [Math.log((width.to_f / height) / target).abs.round(4), -(width * height)]
      end
    end
  end
end
