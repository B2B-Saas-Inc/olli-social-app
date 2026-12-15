# frozen_string_literal: true

# One event to be delivered to one endpoint, and what became of each attempt.
# It keeps the status code and the error's class, never a response body.
class WebhookDelivery < ApplicationRecord
  # Waits between attempts: 8 attempts over about 22 hours.
  BACKOFF = [1.minute, 5.minutes, 20.minutes, 1.hour, 3.hours, 6.hours, 12.hours].freeze
  MAX_ATTEMPTS = BACKOFF.size + 1
  MAX_AGE = 24.hours

  belongs_to :webhook_endpoint

  before_validation { self.request_id ||= SecureRandom.uuid }

  validates :event, inclusion: { in: WebhookEndpoint::EVENTS }

  scope :pending, -> { where(delivered_at: nil).where.not(next_attempt_at: nil) }

  def delivered?
    delivered_at.present?
  end

  # When the next attempt is due after the one that just failed, or nil when
  # the delivery has run out of attempts or time.
  def next_retry_time(now = Time.current)
    wait = BACKOFF[attempts - 1]
    return unless wait

    time = now + wait
    time if time <= created_at + MAX_AGE
  end
end
