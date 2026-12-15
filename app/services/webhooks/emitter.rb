# frozen_string_literal: true

module Webhooks
  # Hands a post's outcome to the webhook fan-out. It only enqueues one job and
  # swallows every error: a webhook problem must never change what happened to
  # the post, and nothing here makes an HTTP request.
  module Emitter
    # error_code: a short machine code for post.failed; never a provider's text.
    def self.post_event(event_name, calendar_event, error_code: nil)
      FanOutWebhookEventJob.perform_later(event_name, calendar_event.id, Time.current.iso8601(3), error_code)
    rescue StandardError => e
      Rails.logger.warn("[Webhooks::Emitter] Could not queue #{event_name} for CalendarEvent #{calendar_event.id}: #{e.class}")
    end
  end
end
