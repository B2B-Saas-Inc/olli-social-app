# frozen_string_literal: true

module Linkedin
  # Each active member's reach on their personal LinkedIn posts in a period,
  # from the numbers Linkedin::MemberAnalyticsSync read through their own
  # connection, plus their profile-wide numbers and what stopped a read.
  class EmployeeReach
    MEASURED = "calendar_events.linkedin_metrics->>'impressions_source' = 'member_analytics'"
    COLUMNS = [
      "calendar_events.user_id",
      "COUNT(*)",
      "COUNT(*) FILTER (WHERE #{MEASURED})",
      "COALESCE(SUM((calendar_events.linkedin_metrics->>'impressions')::int) FILTER (WHERE #{MEASURED}), 0)",
      "COALESCE(SUM((calendar_events.linkedin_metrics->>'members_reached')::int) FILTER (WHERE #{MEASURED}), 0)",
      "COALESCE(SUM((calendar_events.linkedin_metrics->>'clicks')::int) FILTER (WHERE #{MEASURED}), 0)",
      "COALESCE(SUM((calendar_events.linkedin_metrics->>'likes')::int), 0)",
      "COALESCE(SUM((calendar_events.linkedin_metrics->>'comments')::int), 0)",
      "COALESCE(SUM((calendar_events.linkedin_metrics->>'shares')::int), 0)",
      "MAX(calendar_events.linkedin_metrics->>'analytics_synced_at')"
    ].map { |sql| Arel.sql(sql) }.freeze
    KEYS = %i[posts posts_read impressions members_reached clicks likes comments shares].freeze

    def initialize(workspace)
      @workspace = workspace
    end

    # Highest impressions first; members with no connection are listed too, so
    # an admin can see who still has to connect.
    def rows(start_date, end_date)
      totals = post_totals(start_date, end_date)
      connections = linkedin_connections
      followers = latest_followers(connections.values)

      rows = @workspace.workspace_memberships.active_members.includes(:user).map do |membership|
        user = membership.user
        row(user, totals[user.id], connections[user.id], followers)
      end
      rows.sort_by { |row| [-row[:impressions], -row[:posts], row[:user][:display_name].to_s] }
    end

    private

    def post_totals(start_date, end_date)
      @workspace.calendar_events
                .where(platform: "linkedin", status: :published, scheduled_for: start_date..end_date)
                .where("calendar_events.author_type IS DISTINCT FROM 'organization'")
                .group(:user_id)
                .pluck(*COLUMNS)
                .to_h { |user_id, *values| [user_id, values] }
    end

    # One LinkedIn connection per member: a working one before one LinkedIn
    # signed out.
    def linkedin_connections
      @workspace.integrations.where(platform: "linkedin", status: %i[active error])
                .order(:status, :created_at)
                .group_by(&:user_id)
                .transform_values(&:first)
    end

    def latest_followers(integrations)
      FollowerSnapshot.where(integration_id: integrations.map(&:id), platform: "linkedin")
                      .order(:snapshot_date)
                      .pluck(:integration_id, :follower_count)
                      .to_h
    end

    def row(user, values, integration, followers)
      values ||= ([0] * KEYS.size) + [nil]
      counts = KEYS.zip(values.first(KEYS.size).map(&:to_i)).to_h
      settings = integration&.platform_settings.to_h
      profile = settings[MemberAnalyticsSync::PROFILE].to_h
      problem = settings[MemberAnalyticsSync::PROBLEM]

      {
        user: { id: user.id, display_name: user.display_name || user.full_name, photo_url: user.photo_url },
        connection: connection_state(integration),
        **counts,
        profile_impressions_30d: profile["impressions"],
        profile_members_reached_30d: profile["members_reached"],
        followers: integration && followers[integration.id],
        last_read_at: [values.last, profile["synced_at"]].compact.max,
        problem: problem&.slice("message", "failed", "at")
      }
    end

    def connection_state(integration)
      return "not_connected" unless integration

      integration.status_active? ? "connected" : "reconnect"
    end
  end
end
