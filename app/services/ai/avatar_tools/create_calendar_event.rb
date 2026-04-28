# frozen_string_literal: true

module Ai
  module AvatarTools
    # Schedules a new content post on the calendar.
    class CreateCalendarEvent < BaseTool
      def self.definition
        {
          name: "create_calendar_event",
          description: "Schedule a new content post on the calendar.",
          parameters: {
            type: "object",
            properties: {
              title: { type: "string", description: "Post title (required)" },
              content: { type: "string", description: "Post body content" },
              platform: { type: "string", enum: %w[linkedin twitter facebook instagram], description: "Target platform (default: linkedin)" },
              scheduled_for: { type: "string", format: "date-time", description: "When to publish (ISO 8601)" },
              campaign_id: { type: "integer", description: "Associate with a campaign" }
            },
            required: ["title", "scheduled_for"]
          }
        }
      end

      # Create a calendar event for the current user.
      #
      # @param input [Hash] required: "title", "scheduled_for"
      # @return [Hash] :success and :event or :errors
      def call(input)
        event = workspace.calendar_events.new(
          title: input["title"], body: input["content"],
          platform: input["platform"] || "linkedin",
          scheduled_for: input["scheduled_for"], status: "scheduled",
          campaign_id: input["campaign_id"], user: user
        )

        if event.save
          { success: true, event: { id: event.id, title: event.title, scheduled_for: event.scheduled_for } }
        else
          { success: false, errors: event.errors.full_messages }
        end
      end
    end
  end
end
