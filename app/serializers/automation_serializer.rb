# frozen_string_literal: true

# An automation with its sentence (spec 7.1, 12.2). Never includes the webhook
# secret: only rotate_secret returns one, once (spec 13.2 rule 6).
class AutomationSerializer
  include JSONAPI::Serializer

  set_type :automation
  attributes :name, :enabled, :trigger_type, :rss_feed_id, :field_map, :studio_template_id, :campaign_id,
             :prompt_mode, :social_account_ids, :schedule_mode, :hold_for_approval, :writer, :consecutive_failures,
             :last_run_at, :created_by_id, :created_at, :updated_at

  attribute :summary, &:summary

  attribute :webhook_url do |automation|
    next unless automation.webhook? && automation.webhook_token

    # API_BASE_URL is set with or without /v1 elsewhere in the app.
    origin = (ENV["API_BASE_URL"].presence || (Rails.env.production? ? "https://api.ollisocial.com" : "http://localhost:3000"))
             .delete_suffix("/").delete_suffix("/v1")
    "#{origin}/v1/hooks/in/#{automation.webhook_token}"
  end

  attribute :has_secret do |automation|
    automation.webhook? && automation.webhook_secret.present?
  end

  attribute :rss_feed_name do |automation|
    automation.rss_feed&.name.presence || automation.rss_feed&.url
  end

  attribute :studio_template_name do |automation|
    automation.studio_template&.name
  end

  attribute :campaign_title do |automation|
    automation.campaign&.title
  end

  attribute :prompt_count do |automation|
    automation.prompts.count
  end

  attribute :run_count do |automation|
    automation.runs.real.count
  end

  attribute :problems, &:readiness_problems
end
