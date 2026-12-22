# frozen_string_literal: true

module Amplification
  # Copies each amplified post's numbers from the published posts they point
  # at, as the existing metric syncs last read them (LinkedinSyncJob and
  # PostMetrics::Sync) or the browser extension sent them (PostImports::RedditPost).
  # A post Olli does not know has no numbers to copy.
  class Metrics
    KEYS = %w[impressions likes comments shares].freeze
    LOOKBACK = 90.days

    def initialize(workspace)
      @workspace = workspace
    end

    # Returns how many amplified posts got numbers.
    def call
      posts = @workspace.amplification_posts.where(created_at: LOOKBACK.ago..).to_a
      return 0 if posts.empty?

      wanted = posts.flat_map { |post| post.targets.filter_map { |t| [t["platform"], t["id"]] if t["id"] } }.uniq
      events = events_for(wanted)
      posts.filter_map { |post| store(post, events) }.size
    end

    private

    # { [platform, post id] => metrics }
    def events_for(wanted)
      ids = wanted.map(&:last)
      @workspace.calendar_events.status_published.where(platform: wanted.map(&:first).uniq)
                .where("calendar_events.external_post_id IN (:ids) OR calendar_events.linkedin_post_id IN (:ids)", ids: ids)
                .each_with_object({}) do |event, found|
                  metrics = event.performance_metrics
                  next if metrics.blank?

                  [event.external_post_id, event.linkedin_post_id].compact_blank.uniq.each { |id| found[[event.platform, id]] = metrics }
                end
    end

    # The post, once its numbers are stored; nil when none were found.
    def store(post, events)
      by_network = post.targets.each_with_object({}) do |target, networks|
        metrics = events[[target["platform"], target["id"]]]
        next unless metrics

        networks[target["platform"]] = KEYS.index_with { |key| metrics[key].to_i }
        # Reddit counts views, which are its posts' reach.
        networks[target["platform"]]["impressions"] = metrics["views"].to_i if target["platform"] == "reddit"
      end
      return if by_network.empty?

      totals = KEYS.index_with { |key| by_network.values.sum { |numbers| numbers[key] } }
      # Only the numbers change, so no validation or callback runs.
      post.update_column(:metrics, totals.merge("by_network" => by_network, "synced_at" => Time.current.utc.iso8601))
      post
    end
  end
end
