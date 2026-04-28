# frozen_string_literal: true

# Job: PosthogEventJob
# Sends analytics events to PostHog asynchronously via Solid Queue.
# This job is the primary mechanism for all PostHog event delivery,
# including AI usage tracking ($ai_generation events) that were
# previously sent synchronously and blocked response delivery.
#
# Retry strategy: 3 attempts with exponential backoff for transient errors.
# Permanently discards events if PostHog is unreachable after all retries.
class PosthogEventJob < ApplicationJob
  queue_as :low_priority

  # Retry up to 3 times with exponential backoff for transient network errors
  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  # Discard permanently if PostHog is unreachable (no point retrying indefinitely)
  discard_on Faraday::ConnectionFailed

  # Discard on timeout to prevent job queue backup when PostHog is slow
  discard_on Faraday::TimeoutError

  # Sends an event to PostHog's /capture/ endpoint.
  # Supports both keyword arguments (preferred) and legacy hash-based invocation.
  def perform(distinct_id: nil, event: nil, properties: {}, timestamp: nil, **payload)
    api_key = PosthogService::API_KEY
    host = PosthogService::HOST

    return if api_key.blank?

    # Support legacy hash-based invocation from older callers
    if distinct_id.nil? && payload[:api_key].present?
      send_raw_event(payload, host)
      return
    end

    body = {
      api_key: api_key,
      event: event,
      distinct_id: distinct_id,
      properties: (properties || {}).merge("$lib" => "olli-rails"),
      timestamp: timestamp || Time.current.iso8601
    }

    conn = build_connection(host)
    conn.post("/capture/") do |req|
      req.headers["Content-Type"] = "application/json"
      req.body = body.to_json
    end
  rescue Faraday::Error => e
    Rails.logger.warn("[PosthogEventJob] Failed to send event '#{event}': #{e.message}")
    raise unless e.is_a?(Faraday::ConnectionFailed) || e.is_a?(Faraday::TimeoutError)
  end

  private

  # Sends a raw pre-formatted event payload (legacy support).
  def send_raw_event(payload, host)
    conn = build_connection(host)
    body = payload.merge("$lib" => "olli-rails")

    conn.post("/capture/") do |req|
      req.headers["Content-Type"] = "application/json"
      req.body = body.to_json
    end
  rescue Faraday::Error => e
    Rails.logger.warn("[PosthogEventJob] Failed to send raw event: #{e.message}")
  end

  # Builds a configured Faraday connection with timeouts for PostHog API calls.
  def build_connection(host)
    Faraday.new(url: host) do |f|
      f.request :json
      f.response :raise_error
      f.adapter Faraday.default_adapter
      f.options.timeout = 10
      f.options.open_timeout = 5
    end
  end
end
