# frozen_string_literal: true

# Feature flag service backed by PostHog.
# Uses the PostHog Decide API for flag evaluation and the Feature Flags API for management.
class FeatureFlagService
  API_KEY = ENV.fetch("POSTHOG_API_KEY", "").freeze
  PERSONAL_API_KEY = ENV["POSTHOG_PERSONAL_API_KEY"].freeze
  PROJECT_ID = ENV["POSTHOG_PROJECT_ID"].freeze
  APP_HOST = ENV.fetch("POSTHOG_APP_HOST", "https://us.posthog.com").freeze
  DECIDE_HOST = ENV.fetch("POSTHOG_HOST", "https://us.i.posthog.com").freeze

  CACHE_TTL = 1.minute

  class << self
    # Check if a single flag is enabled for a given context.
    def enabled?(flag_name, workspace: nil, user: nil)
      distinct_id = resolve_distinct_id(workspace: workspace, user: user)
      return false if distinct_id.blank?

      cache_key = "posthog_ff:#{flag_name}:#{distinct_id}"
      Rails.cache.fetch(cache_key, expires_in: CACHE_TTL) do
        result = decide(distinct_id, groups: workspace_group(workspace))
        !!result.dig("featureFlags", flag_name.to_s)
      end
    rescue StandardError => e
      Rails.logger.warn("[FeatureFlagService] Check failed for '#{flag_name}': #{e.message}")
      false
    end

    # Fetch all flags for a workspace/user context.
    def flags_for(workspace:, user:)
      distinct_id = resolve_distinct_id(workspace: workspace, user: user)
      return {} if distinct_id.blank?

      cache_key = "posthog_ff_all:#{distinct_id}:#{workspace&.id}"
      Rails.cache.fetch(cache_key, expires_in: CACHE_TTL) do
        result = decide(distinct_id, groups: workspace_group(workspace))
        (result["featureFlags"] || {}).transform_values { |v| !!v }
      end
    rescue StandardError => e
      Rails.logger.warn("[FeatureFlagService] Flags fetch failed: #{e.message}")
      {}
    end

    # --- Management API (for admin CRUD) ---

    def list_flags
      api_get("/api/environments/#{PROJECT_ID}/feature_flags/?limit=100")
    end

    def get_flag(key)
      flags = api_get("/api/environments/#{PROJECT_ID}/feature_flags/?search=#{CGI.escape(key)}")
      (flags["results"] || []).find { |f| f["key"] == key }
    end

    def create_flag(key:, name:, description: nil, active: true, rollout_percentage: 100)
      api_post("/api/environments/#{PROJECT_ID}/feature_flags/", {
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
      if rollout_percentage
        body[:filters] = { groups: [{ properties: [], rollout_percentage: rollout_percentage }] }
      end
      api_patch("/api/environments/#{PROJECT_ID}/feature_flags/#{flag_id}/", body)
    end

    def delete_flag(flag_id)
      api_delete("/api/environments/#{PROJECT_ID}/feature_flags/#{flag_id}/")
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

    # Call PostHog's /decide endpoint to evaluate all flags at once
    def decide(distinct_id, groups: {})
      conn = build_connection(DECIDE_HOST)
      response = conn.post("/decide/?v=3") do |req|
        req.headers["Content-Type"] = "application/json"
        req.body = {
          api_key: API_KEY,
          distinct_id: distinct_id,
          groups: groups
        }.to_json
      end

      raise "PostHog Decide returned #{response.status}" unless response.success?
      JSON.parse(response.body)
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
      unless response.success? || response.status == 204
        raise "PostHog API #{response.status}: #{response.body.to_s.truncate(200)}"
      end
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
