# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists scheduled calendar events with optional filters.
    class GetCalendarEvents < BaseTool
      def self.definition
        {
          name: "get_calendar_events",
          description: "List scheduled content and calendar events. Can filter by platform, status, date range.",
          parameters: {
            type: "object",
            properties: {
              platform: { type: "string", enum: %w[linkedin twitter facebook instagram], description: "Filter by platform" },
              status: { type: "string", enum: %w[scheduled published failed], description: "Filter by status" },
              user_id: { type: "integer", description: "Filter by user ID" },
              start_date: { type: "string", format: "date", description: "Start of date range" },
              end_date: { type: "string", format: "date", description: "End of date range" },
              upcoming: { type: "boolean", description: "Only show upcoming events" },
              limit: { type: "integer", description: "Max results (default: 20)" }
            }
          }
        }
      end

      # Query calendar events with the provided filters.
      #
      # @param input [Hash] optional filter keys
      # @return [Hash] :events array and :total count
      def call(input)
        events = workspace.calendar_events
        events = events.by_platform(input["platform"]) if input["platform"].present?
        events = events.by_status(input["status"]) if input["status"].present?
        events = events.by_user(input["user_id"]) if input["user_id"].present?

        if input["start_date"].present? && input["end_date"].present?
          events = events.in_range(input["start_date"], input["end_date"])
        elsif input["upcoming"]
          events = events.upcoming
        end

        events = events.limit(input["limit"] || 20).order(scheduled_for: :asc)

        {
          events: events.map { |e|
            {
              id: e.id, title: e.title, platform: e.platform, status: e.status,
              scheduled_for: e.scheduled_for,
              user: e.user&.display_name || e.user&.email,
              campaign_id: e.campaign_id
            }
          },
          total: events.count
        }
      end
    end
  end
end
