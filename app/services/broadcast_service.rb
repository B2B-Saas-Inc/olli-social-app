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

    def broadcast_activity(workspace:, event_type:, data:)
      ActionCable.server.broadcast(
        "activity_feed_#{workspace.id}",
        {
          type: event_type,
          data: data,
          timestamp: Time.current.iso8601
        }
      )
    rescue StandardError => e
      Rails.logger.warn("[BroadcastService] Failed to broadcast activity: #{e.message}")
    end

    def broadcast_draft_update(workspace:, draft:)
      broadcast_activity(
        workspace: workspace,
        event_type: "draft_updated",
        data: serialize_resource(DraftSerializer, draft)
      )
    end

    def broadcast_campaign_update(workspace:, campaign:)
      broadcast_activity(
        workspace: workspace,
        event_type: "campaign_updated",
        data: serialize_resource(CampaignSerializer, campaign)
      )
    end

    def broadcast_calendar_event_update(workspace:, calendar_event:)
      broadcast_activity(
        workspace: workspace,
        event_type: "calendar_event_updated",
        data: serialize_resource(CalendarEventSerializer, calendar_event)
      )
    end

    def broadcast_member_joined(workspace:, membership:)
      broadcast_activity(
        workspace: workspace,
        event_type: "member_joined",
        data: serialize_resource(WorkspaceMembershipSerializer, membership)
      )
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

    def serialize_resource(serializer_class, resource)
      serializer_class.new(resource).serializable_hash[:data]
    end
  end
end
