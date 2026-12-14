# frozen_string_literal: true

# Reminds the person who scheduled a post about an hour before it goes out.
# Runs every 5 minutes (config/recurring.yml). The 10-minute window means each
# post is seen on two runs; a reminder already sent for the same time is not
# sent again, and a post moved to a new time is reminded again.
class CalendarReminderJob < ApplicationJob
  queue_as :default

  NOTIFICATION_TYPE = "calendar_reminder"

  def perform
    window_start = 55.minutes.from_now
    window_end = 65.minutes.from_now

    upcoming_events = CalendarEvent
                      .where(status: :scheduled)
                      .where(scheduled_for: window_start..window_end)
                      .includes(:user, :workspace)

    upcoming_events.find_each do |event|
      send_reminder(event) unless reminded?(event)
    end
  end

  private

  def reminded?(event)
    event.workspace.notifications
         .where(user_id: event.user_id, notification_type: NOTIFICATION_TYPE)
         .exists?(["data @> ?", { calendar_event_id: event.id, scheduled_for: event.scheduled_for.iso8601 }.to_json])
  end

  def send_reminder(event)
    platform = Social::PostRules::NAMES.fetch(event.platform, event.platform.to_s.capitalize.presence || "your network")

    NotificationService.new(workspace: event.workspace).notify(
      user: event.user,
      title: "Your post goes out in about an hour",
      notification_type: NOTIFICATION_TYPE,
      body: "'#{event.title}' is scheduled for #{platform} in about an hour.",
      link: "/calendar/#{event.id}",
      metadata: {
        calendar_event_id: event.id,
        platform: event.platform,
        scheduled_for: event.scheduled_for.iso8601
      }
    )
  rescue StandardError => e
    Rails.logger.error("[CalendarReminderJob] Failed to send reminder for event #{event.id}: #{e.message}")
  end
end
