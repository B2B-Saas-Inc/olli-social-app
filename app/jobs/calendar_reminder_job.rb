# frozen_string_literal: true

class CalendarReminderJob < ApplicationJob
  queue_as :default

  def perform
    # Find all calendar events scheduled to start in 55-65 minutes (1-hour reminder window)
    # This window allows the job to run every 5 minutes without missing events
    window_start = 55.minutes.from_now
    window_end = 65.minutes.from_now

    upcoming_events = CalendarEvent
                      .where(status: :scheduled)
                      .where(scheduled_for: window_start..window_end)
                      .includes(:user, :workspace)

    Rails.logger.info("[CalendarReminderJob] Found #{upcoming_events.count} upcoming events to remind")

    upcoming_events.find_each do |event|
      send_reminder(event)
    end
  end

  private

  def send_reminder(event)
    notification_service = NotificationService.new(workspace: event.workspace)

    notification_service.notify(
      user: event.user,
      title: "Upcoming Post Reminder",
      notification_type: "content_published",
      body: "Your post '#{event.title}' on #{event.platform&.capitalize || "unknown platform"} is scheduled in about 1 hour.",
      link: "/calendar",
      metadata: {
        calendar_event_id: event.id,
        platform: event.platform,
        scheduled_for: event.scheduled_for.iso8601
      }
    )
  rescue StandardError => e
    Rails.logger.error(
      "[CalendarReminderJob] Failed to send reminder for event #{event.id}: #{e.message}"
    )
  end
end
