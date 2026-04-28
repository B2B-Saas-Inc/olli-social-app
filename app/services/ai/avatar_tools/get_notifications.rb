# frozen_string_literal: true

module Ai
  module AvatarTools
    # Retrieves notifications for the current user.
    class GetNotifications < BaseTool
      def self.definition
        {
          name: "get_notifications",
          description: "Get recent notifications for the current user.",
          parameters: { type: "object", properties: {
            unread_only: { type: "boolean", description: "Only show unread notifications" },
            limit: { type: "integer", description: "Max results (default: 10)" }
          } }
        }
      end

      def call(input)
        notifications = workspace.notifications.where(user: user)
        notifications = notifications.unread if input["unread_only"]
        notifications = notifications.limit(input["limit"] || 10).order(created_at: :desc)
        {
          notifications: notifications.map { |n|
            { id: n.id, title: n.title, notification_type: n.notification_type,
              read: n.read?, created_at: n.created_at }
          },
          unread_count: workspace.notifications.where(user: user).unread.count
        }
      end
    end
  end
end
