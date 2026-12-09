# frozen_string_literal: true

namespace :assets do
  desc "Queue og:image thumbnails for links and first frames for videos saved before they existed"
  task backfill_previews: :environment do
    counts = Assets::PreviewBackfill.call
    puts "Queued #{counts["link"]} link and #{counts["video"]} video thumbnails."
  end
end
