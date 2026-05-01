# frozen_string_literal: true

module Recurring
  class NightlyAnalyticsJob < ApplicationJob
    queue_as :default

    def perform
      yesterday = Date.yesterday
      range = yesterday.all_day

      stats = {
        workspaces_processed: 0,
        total_published: 0,
        total_page_views: 0,
        total_new_visitors: 0
      }

      Workspace.active.find_each do |workspace|
        # Count published calendar events from yesterday
        published_count = workspace.calendar_events
                                   .where(status: :published)
                                   .where(created_at: range)
                                   .count

        # Count page views from yesterday
        page_view_count = workspace.page_views
                                   .where(created_at: range)
                                   .count

        # Count new visitor sessions from yesterday
        new_visitor_count = workspace.visitor_sessions
                                     .where(first_seen_at: range)
                                     .count

        # Count AI usage from yesterday
        ai_tokens = workspace.ai_usage_logs
                             .where(created_at: range)
                             .sum(Arel.sql("input_tokens + output_tokens"))

        stats[:workspaces_processed] += 1
        stats[:total_published] += published_count
        stats[:total_page_views] += page_view_count
        stats[:total_new_visitors] += new_visitor_count

        Rails.logger.info(
          "[NightlyAnalytics] Workspace #{workspace.id} (#{workspace.slug}): " \
          "#{published_count} published, #{page_view_count} page views, " \
          "#{new_visitor_count} new visitors, #{ai_tokens} AI tokens"
        )
      end

      Rails.logger.info(
        "[NightlyAnalytics] Completed: #{stats[:workspaces_processed]} workspaces, " \
        "#{stats[:total_published]} published events, #{stats[:total_page_views]} page views, " \
        "#{stats[:total_new_visitors]} new visitors"
      )
    end
  end
end
