# frozen_string_literal: true

module Feed
  # Tells admins that items wait for approval (spec 6.4), at most once an hour
  # per workspace. The notice counts everything waiting at that moment.
  class PendingNotice
    INTERVAL = 1.hour

    def initialize(workspace)
      @workspace = workspace
    end

    def item_waiting
      return if @workspace.notifications.where(notification_type: "feed_item_pending")
                          .exists?(created_at: INTERVAL.ago..)

      count = @workspace.feed_items.pending.count
      return if count.zero?

      NotificationService.new(workspace: @workspace).notify_admins(
        title: count == 1 ? "An item is waiting for approval" : "#{count} items are waiting for approval",
        body: "Approve them to add them to the feed.",
        notification_type: "feed_item_pending", link: "/feed?tab=approvals",
        metadata: { pending_count: count }
      )
    rescue StandardError => e
      Rails.logger.warn("[Feed::PendingNotice] #{@workspace.id}: #{e.class}")
    end
  end
end
