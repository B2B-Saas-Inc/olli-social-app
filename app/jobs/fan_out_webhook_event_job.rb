# frozen_string_literal: true

# Turns one post outcome into a delivery for each endpoint that wants it.
class FanOutWebhookEventJob < ApplicationJob
  queue_as :integrations

  def perform(event_name, calendar_event_id, occurred_at, error_code = nil)
    calendar_event = CalendarEvent.find_by(id: calendar_event_id)
    return unless calendar_event

    payload = Webhooks::Payload.post(event_name, calendar_event, occurred_at: occurred_at, error_code: error_code)
    WebhookEndpoint.active.where(workspace_id: calendar_event.workspace_id).subscribed_to(event_name).find_each do |endpoint|
      delivery = endpoint.deliveries.create!(event: event_name, payload: payload, next_attempt_at: Time.current)
      DeliverWebhookJob.perform_later(delivery.id)
    end
  end
end
