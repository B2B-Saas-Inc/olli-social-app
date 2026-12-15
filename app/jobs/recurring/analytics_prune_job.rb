# frozen_string_literal: true

module Recurring
  # Raw rows are kept for 180 days. A click or a view is a count and a few
  # coarse labels (country, device, source); nothing here is needed after that.
  class AnalyticsPruneJob < ApplicationJob
    queue_as :low_priority

    RETENTION = 180.days

    def perform
      cutoff = RETENTION.ago
      clicks = ShortLinkClick.where(clicked_at: ...cutoff).in_batches(of: 10_000).delete_all
      views = BioPageView.where(viewed_at: ...cutoff).in_batches(of: 10_000).delete_all
      Rails.logger.info("[AnalyticsPrune] Removed #{clicks} short-link clicks and #{views} Link in bio views")
    end
  end
end
