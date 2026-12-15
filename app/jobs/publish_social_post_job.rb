# frozen_string_literal: true

# Publishes one calendar event that Social::Dispatcher has claimed.
# Runs on the publishing queue, which has workers of its own (config/queue.yml).
class PublishSocialPostJob < ApplicationJob
  queue_as :publishing

  def perform(calendar_event_id)
    return unless Social::Dispatcher.start(calendar_event_id)

    Social::Publisher.new(CalendarEvent.find(calendar_event_id)).call
  rescue Social::Publishers::NotReady => e
    Social::Dispatcher.check_again(calendar_event_id, wait: e.wait)
  end
end
