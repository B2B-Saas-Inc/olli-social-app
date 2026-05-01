# frozen_string_literal: true

class StripeWebhookJob < ApplicationJob
  queue_as :default
  retry_on StandardError, wait: :polynomially_longer, attempts: 5
  discard_on ActiveRecord::RecordNotFound

  def perform(event_id:, event_type:, data:)
    Rails.logger.info("[StripeWebhookJob] Processing: #{event_type} (#{event_id})")

    service = ::StripeIntegration::WebhookService.new
    service.process(event_id: event_id, event_type: event_type, data: data)

    Rails.logger.info("[StripeWebhookJob] Completed: #{event_type} (#{event_id})")
  end
end
