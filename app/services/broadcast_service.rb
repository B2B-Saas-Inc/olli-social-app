# frozen_string_literal: true

class BroadcastService
  class << self
    def broadcast_notification(user:, workspace:, notification:)
      ActionCable.server.broadcast(
        "notifications_#{user.id}_#{workspace.id}",
        {
          type: "new_notification",
          notification: serialize_notification(notification)
        }
      )
    rescue StandardError => e
      Rails.logger.warn("[BroadcastService] Failed to broadcast notification: #{e.message}")
    end

    # Tells open apps that something in the workspace changed. No record goes
    # with it: every member hears this, and the app fetches what they may see.
    def broadcast_activity(workspace_id:, event_type:, id: nil)
      ActionCable.server.broadcast("activity_feed_#{workspace_id}", { type: event_type, id: id })
    rescue StandardError => e
      Rails.logger.warn("[BroadcastService] Failed to broadcast activity: #{e.message}")
    end

    # broadcast_activity once the surrounding transaction commits, and once for
    # each kind of change in it, so a series of a year of events is one message.
    # It names a record only when that was the only one.
    def announce_activity(workspace_id:, event_type:, id: nil)
      transaction = ActiveRecord::Base.current_transaction
      pending = (ActiveSupport::IsolatedExecutionState[:pending_activity] ||= {})
      key = [transaction, workspace_id, event_type]

      if pending.key?(key)
        pending[key] = nil unless pending[key] == id
        return
      end

      pending[key] = id
      transaction.after_rollback { pending.delete(key) }
      transaction.after_commit do
        broadcast_activity(workspace_id: workspace_id, event_type: event_type, id: pending.delete(key))
      end
    end

    private

    def serialize_notification(notification)
      {
        id: notification.id,
        type: "notification",
        attributes: {
          notification_type: notification.notification_type,
          title: notification.title,
          body: notification.body,
          data: notification.data,
          read: notification.read_at.present?,
          read_at: notification.read_at,
          created_at: notification.created_at.iso8601
        }
      }
    end
  end
end
