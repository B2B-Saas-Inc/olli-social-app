# frozen_string_literal: true

module Assets
  # Queues thumbnails for Library assets saved before thumbnails existed: link
  # assets without an og:image and videos without a first frame. A page already
  # read and found to have no image is skipped; a preview queued over an hour
  # ago and never finished is queued again. The jobs run two at a time.
  module PreviewBackfill
    module_function

    # The number of jobs queued, by asset type.
    STALE_AFTER = 1.hour

    def call(workspace: nil)
      counts = Hash.new(0)
      scope = workspace ? workspace.assets : Asset.all
      scope.where(asset_type: %i[video link], thumbnail_kind: nil)
           .where("preview_status IS NULL OR preview_status = 'failed' OR " \
                  "(preview_status = 'pending' AND (preview_checked_at IS NULL OR preview_checked_at < ?))", STALE_AFTER.ago)
           .find_each do |asset|
        next if asset.asset_type_link? && asset.url.blank?
        next if asset.asset_type_video? && !asset.file.attached?

        asset.queue_preview
        counts[asset.asset_type] += 1
      end
      counts
    end
  end
end
