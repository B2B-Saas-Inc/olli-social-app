# frozen_string_literal: true

# Delivers one event straight to PostHog's capture endpoint. Used for AI
# observability events: they carry prompts and replies, and posthog-ruby drops
# any event over 32 KB, while the endpoint accepts up to 1 MB.
class PosthogEventJob < ApplicationJob
  queue_as :low_priority

  # Arguments hold prompt and reply text, which must not reach the logs.
  self.log_arguments = false

  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  def perform(distinct_id:, event:, properties: {}, timestamp: nil)
    api_key = ENV["POSTHOG_API_KEY"].presence
    return unless api_key

    conn = Faraday.new(url: PosthogService.ingest_host) do |f|
      f.response :raise_error
      f.options.timeout = 10
      f.options.open_timeout = 5
      f.adapter Faraday.default_adapter
    end

    conn.post("/i/v0/e/") do |req|
      req.headers["Content-Type"] = "application/json"
      req.body = {
        api_key: api_key,
        event: event,
        distinct_id: distinct_id,
        properties: (properties || {}).merge("$lib" => "olli-rails", "environment" => Rails.env.to_s),
        timestamp: timestamp || Time.current.iso8601(3)
      }.to_json
    end
  end
end
