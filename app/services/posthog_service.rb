# frozen_string_literal: true

# Server-side product events. Sent through the posthog-ruby client configured in
# config/initializers/posthog.rb, which batches on a background thread.
class PosthogService
  class << self
    def enabled?
      ENV["POSTHOG_API_KEY"].present? && PostHog.initialized?
    end

    def ingest_host
      ENV["POSTHOG_INGEST_HOST"].presence || "https://us.i.posthog.com"
    end

    # Never raises: analytics must not break the request that triggered it.
    def capture(distinct_id:, event:, properties: {}, groups: nil)
      return unless enabled?

      properties = properties.deep_stringify_keys
      groups ||= { "workspace" => properties["workspace_id"].to_s } if properties["workspace_id"].present?
      PostHog.capture({ distinct_id: distinct_id.to_s, event: event, properties: properties, groups: groups }.compact)
    rescue StandardError => e
      Rails.logger.warn("[PostHog] Failed to capture '#{event}': #{e.message}")
    end

    # Convenience methods for common events
    def track_signup(user:)
      capture(
        distinct_id: user.id,
        event: "user_signed_up",
        properties: {
          email: user.email,
          display_name: user.display_name,
          referred_by: user.referred_by_id
        }
      )
    end

    def track_workspace_created(user:, workspace:)
      capture(
        distinct_id: user.id,
        event: "workspace_created",
        properties: {
          workspace_id: workspace.id,
          workspace_name: workspace.name,
          workspace_slug: workspace.slug
        }
      )
    end

    def track_post_published(user:, workspace:, platform:)
      capture(
        distinct_id: user.id,
        event: "content_published",
        properties: {
          workspace_id: workspace.id,
          platform: platform
        }
      )
    end

    # Identify user for PostHog person profiles
    def identify(user:)
      return unless enabled?

      capture(
        distinct_id: user.id,
        event: "$identify",
        properties: {
          "$set" => {
            email: user.email,
            display_name: user.display_name,
            created_at: user.created_at&.iso8601,
            superadmin: user.superadmin,
            workspace_count: user.workspaces.count
          }
        }
      )
    end

    # Sync workspace group properties to PostHog for feature flag targeting.
    # This allows PostHog to target flags based on plan, subscription status, etc.
    def group_identify(workspace_id, properties = {})
      return unless enabled?

      PostHog.group_identify(group_type: "workspace", group_key: workspace_id.to_s,
                             properties: properties.deep_stringify_keys)
    rescue StandardError => e
      Rails.logger.warn("[PostHog] Failed to identify workspace group: #{e.message}")
    end
  end
end
