# frozen_string_literal: true

# Makes one attempt to deliver a webhook. A 2xx answer is delivery; anything
# else is retried with growing waits (WebhookDelivery::BACKOFF) for up to a day.
# Failures are recorded as a status code or an error class, never a body.
class DeliverWebhookJob < ApplicationJob
  include SsrfGuard

  queue_as :integrations

  TIMEOUT = 10 # seconds, for connecting and for the answer

  def perform(delivery_id)
    delivery = WebhookDelivery.includes(:webhook_endpoint).find_by(id: delivery_id)
    return if delivery.nil? || delivery.delivered?

    endpoint = delivery.webhook_endpoint
    return delivery.update!(next_attempt_at: nil, error_class: "EndpointInactive") unless endpoint.active

    attempt(delivery, endpoint)
  end

  private

  def attempt(delivery, endpoint)
    delivery.attempts += 1
    status, error_class = post(delivery, endpoint)

    delivery.last_status_code = status
    delivery.error_class = error_class
    if status&.between?(200, 299)
      delivery.assign_attributes(delivered_at: Time.current, next_attempt_at: nil, error_class: nil)
    else
      # A test call reports its result once; it is never retried.
      delivery.next_attempt_at = delivery.payload["test"] ? nil : delivery.next_retry_time
    end
    delivery.save!
    self.class.set(wait_until: delivery.next_attempt_at).perform_later(delivery.id) if delivery.next_attempt_at
  end

  # Returns [status code or nil, error class or nil].
  def post(delivery, endpoint)
    validate_url!(endpoint.url) unless Rails.env.local?
    body = delivery.payload.to_json
    timestamp = Time.current.to_i.to_s
    response = connection.post(endpoint.url) do |request|
      request.headers["Content-Type"] = "application/json"
      request.headers["User-Agent"] = "Olli-Webhooks/1"
      request.headers["X-Olli-Webhook-Id"] = endpoint.id
      request.headers["X-Olli-Request-Id"] = delivery.request_id
      request.headers["X-Olli-Timestamp"] = timestamp
      request.headers["X-Olli-Signature"] = Webhooks::Signer.signature(
        secret: endpoint.secret, timestamp: timestamp, request_id: delivery.request_id, body: body
      )
      request.body = body
    end
    [response.status, nil]
  rescue Faraday::Error, SsrfGuard::UnsafeUrlError, OpenSSL::SSL::SSLError, SocketError, SystemCallError => e
    [nil, e.class.name]
  end

  def connection
    Faraday.new do |f|
      f.options.timeout = TIMEOUT
      f.options.open_timeout = TIMEOUT
    end
  end
end
