# frozen_string_literal: true

class SlackEventJob < ApplicationJob
  queue_as :default
  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  def perform(payload)
    event_type = payload["type"]

    case event_type
    when "event_callback"
      ::Slack::EventService.new.process(payload)
    when "app_rate_limited"
      Rails.logger.warn("[SlackEventJob] App rate limited for team: #{payload["team_id"]}")
    else
      Rails.logger.info("[SlackEventJob] Unhandled payload type: #{event_type}")
    end
  end
end
