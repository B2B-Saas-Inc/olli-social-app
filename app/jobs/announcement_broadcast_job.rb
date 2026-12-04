# frozen_string_literal: true

# Pushes superadmin announcements to open web apps. In-app only: nothing here
# sends email or Slack. It runs outside the request because each push is a write
# to Solid Cable, and an announcement may go to every user.
class AnnouncementBroadcastJob < ApplicationJob
  queue_as :default

  def perform(notification_ids)
    notifications = Notification.where(id: notification_ids).includes(:user, :workspace).to_a
    # Read in one query, and without NotificationPreference.for, which would
    # create a row for every recipient who has none.
    preferences = NotificationPreference.where(user_id: notifications.map(&:user_id))
                                        .index_by { |preference| [preference.user_id, preference.workspace_id] }

    notifications.each do |notification|
      preference = preferences[[notification.user_id, notification.workspace_id]]
      next if preference && !preference.channel_enabled?(notification.notification_type, :in_app)

      BroadcastService.broadcast_notification(
        user: notification.user,
        workspace: notification.workspace,
        notification: notification
      )
    end
  end
end
