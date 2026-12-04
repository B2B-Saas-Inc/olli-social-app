# frozen_string_literal: true

# Feature flag service backed by PostHog.
# Uses PostHog's /flags endpoint for evaluation and the Feature Flags API for management.
#
# Local overrides (FeatureFlagOverride) take precedence over PostHog flags.
# PostHog failures are handled gracefully: last-known-good cache is used as
# fallback, and paid workspaces fail-open when no cache is available.
class FeatureFlagService
  API_KEY = ENV.fetch("POSTHOG_API_KEY", "").freeze
  PERSONAL_API_KEY = ENV["POSTHOG_PERSONAL_API_KEY"].freeze
  PROJECT_ID = ENV["POSTHOG_PROJECT_ID"].freeze
  APP_HOST = ENV.fetch("POSTHOG_APP_HOST", "https://us.posthog.com").freeze

  CACHE_TTL = 1.minute
  EXPOSURE_TTL = 24.hours
  FALLBACK_CACHE_TTL = 24.hours

  class << self
    # Check if a single flag is enabled for a given context.
    def enabled?(flag_name, workspace: nil, user: nil)
      distinct_id = resolve_distinct_id(workspace: workspace, user: user)
      return false if distinct_id.blank?

      # Check local override first
      if workspace
        local_override = FeatureFlagOverride.find_by(workspace_id: workspace.id, flag_name: flag_name.to_s)
        return local_override.enabled if local_override
      end

      cache_key = "posthog_ff:#{flag_name}:#{distinct_id}"
      value = Rails.cache.fetch(cache_key, expires_in: CACHE_TTL) do
        evaluate(distinct_id, groups: workspace_group(workspace))[flag_name.to_s].present?
      end
      record_exposure(distinct_id, flag_name.to_s, value, workspace)
      value
    rescue StandardError => e
      Rails.logger.warn("[FeatureFlagService] Check failed for '#{flag_name}': #{e.message}")
      false
    end

    # Fetch all flags for a workspace/user context.
    def flags_for(workspace:, user:)
      distinct_id = resolve_distinct_id(workspace: workspace, user: user)
      return {} if distinct_id.blank?

      posthog_flags = fetch_flags(workspace, distinct_id)
      posthog_flags.each { |key, value| record_exposure(distinct_id, key, value, workspace) }

      # Merge local overrides (takes precedence over PostHog)
      if workspace
        local_overrides = FeatureFlagOverride
                          .where(workspace_id: workspace.id)
                          .pluck(:flag_name, :enabled)
                          .to_h

        posthog_flags.merge(local_overrides)
      else
        posthog_flags
      end
    end

    # --- Management API (for admin CRUD) ---

    def list_flags
      api_get("/api/projects/#{PROJECT_ID}/feature_flags/?limit=100")
    end

    def get_flag(key)
      flags = api_get("/api/projects/#{PROJECT_ID}/feature_flags/?search=#{CGI.escape(key)}")
      (flags["results"] || []).find { |f| f["key"] == key }
    end

    def create_flag(key:, name:, description: nil, active: true, rollout_percentage: 100)
      api_post("/api/projects/#{PROJECT_ID}/feature_flags/", {
                 key: key,
                 name: name || key,
                 description: description || "",
                 active: active,
                 filters: { groups: [{ properties: [], rollout_percentage: rollout_percentage }] }
               })
    end

    def update_flag(flag_id, active: nil, rollout_percentage: nil, description: nil)
      body = {}
      body[:active] = active unless active.nil?
      body[:description] = description unless description.nil?
      body[:filters] = { groups: [{ properties: [], rollout_percentage: rollout_percentage }] } if rollout_percentage
      api_patch("/api/projects/#{PROJECT_ID}/feature_flags/#{flag_id}/", body)
    end

    def delete_flag(flag_id)
      api_delete("/api/projects/#{PROJECT_ID}/feature_flags/#{flag_id}/")
    end

    private

    def resolve_distinct_id(workspace: nil, user: nil)
      # Use workspace ID as distinct_id for workspace-scoped checks,
      # fall back to user ID
      workspace&.id&.to_s || user&.id&.to_s || "anonymous"
    end

    def workspace_group(workspace)
      return {} unless workspace

      { "workspace" => workspace.id.to_s }
    end

    # Fetch flags from PostHog with dual-TTL caching and fail-open for paid workspaces.
    #
    # On success: cache result at 1-minute TTL for freshness, and also write a
    # 24-hour fallback cache entry for resilience.
    #
    # On failure: return the last-known-good fallback cache. If no cache exists,
    # paid workspaces get all module flags enabled (fail-open) while free
    # workspaces get an empty hash (fail-closed).
    def fetch_flags(workspace, distinct_id)
      cache_key = "posthog_ff_all:#{distinct_id}:#{workspace&.id}"
      fallback_key = "posthog_flags_fallback_#{workspace&.id}"

      Rails.cache.fetch(cache_key, expires_in: CACHE_TTL) do
        flags = evaluate(distinct_id, groups: workspace_group(workspace)).transform_values(&:present?)
        Rails.cache.write(fallback_key, flags, expires_in: FALLBACK_CACHE_TTL)
        flags
      end
    rescue StandardError => e
      Rails.logger.warn("[FeatureFlagService] PostHog unavailable: #{e.message}")
      cached = Rails.cache.read(fallback_key)
      return cached if cached.present?

      # For paid workspaces, fail open; for free, fail closed
      if paid_workspace?(workspace)
        default_paid_flags
      else
        {}
      end
    end

    def paid_workspace?(workspace)
      return false unless workspace

      workspace.workspace_subscription&.active? || workspace.workspace_subscription&.trialing?
    end

    def default_paid_flags
      # Return all known module flags as enabled when PostHog is down
      %w[amplify analytics api_access incentives influencers leaderboard prospecting referrals social_inbox].index_with(true)
    end

    # Evaluates every flag for the context. Returns { key => true, false or
    # variant name }. Raises when PostHog could not answer, so callers use the
    # last known values instead of reading every flag as off.
    def evaluate(distinct_id, groups: {})
      conn = build_connection(PosthogService.ingest_host)
      response = conn.post("/flags?v=2") do |req|
        req.headers["Content-Type"] = "application/json"
        req.body = { api_key: API_KEY, distinct_id: distinct_id, groups: groups }.to_json
      end

      raise "PostHog flags returned #{response.status}" unless response.success?

      body = JSON.parse(response.body)
      raise "PostHog flags quota limited" if Array(body["quotaLimited"]).include?("feature_flags")

      flags = body["flags"] || {}
      raise "PostHog could not compute flags" if body["errorsWhileComputingFlags"] && flags.empty?

      flags.reject { |_, detail| detail["failed"] }
           .transform_values { |detail| detail["variant"] || detail["enabled"] }
    end

    # Tells PostHog a flag was read, once a day per context and value. Without
    # this, server-side flags show as never called.
    def record_exposure(distinct_id, flag_name, value, workspace)
      key = "posthog_ff_called:#{distinct_id}:#{flag_name}:#{value}"
      return if Rails.cache.read(key)

      Rails.cache.write(key, true, expires_in: EXPOSURE_TTL)
      PosthogService.capture(
        distinct_id: distinct_id,
        event: "$feature_flag_called",
        groups: workspace_group(workspace),
        properties: {
          "$feature_flag" => flag_name,
          "$feature_flag_response" => value,
          "$feature/#{flag_name}" => value,
          "$process_person_profile" => false
        }
      )
    end

    # --- HTTP helpers for management API ---

    def api_get(path)
      conn = build_connection(APP_HOST)
      response = conn.get(path) do |req|
        req.headers["Authorization"] = "Bearer #{PERSONAL_API_KEY}"
      end
      raise "PostHog API #{response.status}: #{response.body.to_s.truncate(200)}" unless response.success?

      JSON.parse(response.body)
    end

    def api_post(path, body)
      conn = build_connection(APP_HOST)
      response = conn.post(path) do |req|
        req.headers["Authorization"] = "Bearer #{PERSONAL_API_KEY}"
        req.headers["Content-Type"] = "application/json"
        req.body = body.to_json
      end
      raise "PostHog API #{response.status}: #{response.body.to_s.truncate(200)}" unless response.success?

      JSON.parse(response.body)
    end

    def api_patch(path, body)
      conn = build_connection(APP_HOST)
      response = conn.patch(path) do |req|
        req.headers["Authorization"] = "Bearer #{PERSONAL_API_KEY}"
        req.headers["Content-Type"] = "application/json"
        req.body = body.to_json
      end
      raise "PostHog API #{response.status}: #{response.body.to_s.truncate(200)}" unless response.success?

      JSON.parse(response.body)
    end

    def api_delete(path)
      conn = build_connection(APP_HOST)
      response = conn.delete(path) do |req|
        req.headers["Authorization"] = "Bearer #{PERSONAL_API_KEY}"
      end
      # 204 No Content is success for deletes
      raise "PostHog API #{response.status}: #{response.body.to_s.truncate(200)}" unless response.success? || response.status == 204

      true
    end

    def build_connection(host)
      Faraday.new(url: host) do |f|
        f.adapter Faraday.default_adapter
        f.options.timeout = 10
        f.options.open_timeout = 5
      end
    end
  end
end
