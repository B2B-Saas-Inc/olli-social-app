# frozen_string_literal: true

module Feed
  # Deletes items dismissed more than 30 days ago (spec 6.4).
  class PurgeDismissedJob < ApplicationJob
    queue_as :default

    def perform
      FeedItem.dismissed.where(dismissed_at: ...FeedItem::RESTORE_WINDOW.ago).find_each(&:destroy!)
    end
  end
end
