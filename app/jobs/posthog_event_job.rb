# frozen_string_literal: true

class PosthogEventJob < ApplicationJob
  queue_as :low_priority

  # Retry up to 3 times with exponential backoff
  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  # Discard if PostHog is unreachable after retries
  discard_on Faraday::ConnectionFailed

  def perform(distinct_id: nil, event: nil, properties: {}, timestamp: nil, **payload)
    api_key = PosthogService::API_KEY
    host = PosthogService::HOST

    return if api_key.blank?

    # Support legacy hash-based invocation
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

    conn = Faraday.new(url: host) do |f|
      f.request :json
      f.response :raise_error
      f.adapter Faraday.default_adapter
      f.options.timeout = 10
      f.options.open_timeout = 5
    end

    conn.post("/capture/") do |req|
      req.headers["Content-Type"] = "application/json"
      req.body = body.to_json
    end
  rescue Faraday::Error => e
    Rails.logger.warn("[PosthogEventJob] Failed to send event '#{event}': #{e.message}")
    raise unless e.is_a?(Faraday::ConnectionFailed)
  end

  private

  def send_raw_event(payload, host)
    conn = Faraday.new(url: host) do |f|
      f.request :json
      f.response :raise_error
      f.adapter Faraday.default_adapter
      f.options.timeout = 10
      f.options.open_timeout = 5
    end

    body = payload.merge("$lib" => "olli-rails")

    conn.post("/capture/") do |req|
      req.headers["Content-Type"] = "application/json"
      req.body = body.to_json
    end
  rescue Faraday::Error => e
    Rails.logger.warn("[PosthogEventJob] Failed to send raw event: #{e.message}")
  end
end
