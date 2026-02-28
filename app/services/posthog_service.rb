# frozen_string_literal: true

class PosthogService
  API_KEY = ENV.fetch("POSTHOG_API_KEY", "").freeze
  HOST = ENV.fetch("POSTHOG_HOST", "https://app.posthog.com").freeze

  class << self
    # Fire-and-forget event capture via background job
    def capture(distinct_id:, event:, properties: {})
      return if API_KEY.blank?

      PosthogEventJob.perform_later(
        distinct_id: distinct_id.to_s,
        event: event,
        properties: properties.deep_stringify_keys,
        timestamp: Time.current.iso8601
      )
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
      return if API_KEY.blank?

      PosthogEventJob.perform_later(
        distinct_id: user.id.to_s,
        event: "$identify",
        properties: {
          "$set" => {
            email: user.email,
            display_name: user.display_name,
            created_at: user.created_at&.iso8601,
            superadmin: user.superadmin,
            workspace_count: user.workspaces.count
          }
        },
        timestamp: Time.current.iso8601
      )
    end
  end
end
