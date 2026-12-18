# frozen_string_literal: true

module Agents
  module Events
    # Updates the analytics agent's insights after post numbers are synced,
    # once NEW_POSTS posts published since its last run have numbers, at most
    # once every COOLDOWN, and only where there is enough data for findings.
    class InsightRefresh
      NEW_POSTS = 5
      COOLDOWN = 3.days
      CHECK_LIMIT = 200

      def initialize(workspace)
        @workspace = workspace
      end

      # The analytics run, or why it didn't run.
      def call
        problem = reason_to_skip
        return problem if problem

        Analytics.run(workspace: @workspace, user: nil, trigger: "event", input: { "event" => "metrics_synced" })
      end

      private

      def reason_to_skip
        return "agent off" unless Control.allowed?(Analytics.agent_name, @workspace)
        return "ran recently" if last_run_at && last_run_at > COOLDOWN.ago
        return "too few new posts with numbers" if new_posts_with_numbers < NEW_POSTS
        return "not enough data" unless Analytics.enough_data?(@workspace)

        nil
      end

      def last_run_at
        return @last_run_at if defined?(@last_run_at)

        @last_run_at = @workspace.agent_runs.where(agent: Analytics.agent_name).where.not(status: "halted")
                                 .maximum(:created_at)
      end

      def new_posts_with_numbers
        since = last_run_at || Analytics::DEFAULT_DAYS.days.ago
        @workspace.calendar_events.status_published
                  .where(platform: PostMetrics::Coverage::NETWORKS, published_at: since..)
                  .order(published_at: :desc).limit(CHECK_LIMIT)
                  .count { |post| post.performance_metrics.to_h.values_at("likes", "comments", "shares").any? }
      end
    end
  end
end
