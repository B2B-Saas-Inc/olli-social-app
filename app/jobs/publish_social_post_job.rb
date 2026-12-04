# frozen_string_literal: true

# Publishes one calendar event that Social::Dispatcher has claimed.
class PublishSocialPostJob < ApplicationJob
  queue_as :integrations

  def perform(calendar_event_id)
    return unless Social::Dispatcher.start(calendar_event_id)

    Social::Publisher.new(CalendarEvent.find(calendar_event_id)).call
  end
end
