# frozen_string_literal: true

module Ai
  module AvatarTools
    # Updates an existing calendar event (reschedule, change content, etc.).
    class UpdateCalendarEvent < BaseTool
      def self.definition
        {
          name: "update_calendar_event",
          description: "Update a scheduled calendar event. Can reschedule, change content, platform, or campaign association.",
          parameters: {
            type: "object",
            properties: {
              event_id: { type: "string", description: "The calendar event UUID" },
              title: { type: "string", description: "New title" },
              content: { type: "string", description: "New post content" },
              platform: { type: "string", enum: %w[linkedin twitter facebook instagram], description: "Change target platform" },
              scheduled_for: { type: "string", format: "date-time", description: "New publish datetime (ISO 8601)" },
              campaign_id: { type: "string", description: "Associate with a campaign UUID" }
            },
            required: ["event_id"]
          }
        }
      end

      # Apply partial updates to the identified calendar event.
      #
      # @param input [Hash] required: "event_id"
      # @return [Hash] :success and :event or :errors
      def call(input)
        event = workspace.calendar_events.find(input["event_id"])

        attrs = {}
        attrs[:title] = input["title"] if input["title"].present?
        attrs[:body] = input["content"] if input.key?("content")
        attrs[:platform] = input["platform"] if input["platform"].present?
        attrs[:scheduled_for] = input["scheduled_for"] if input.key?("scheduled_for")
        attrs[:campaign_id] = input["campaign_id"] if input.key?("campaign_id")

        if event.update(attrs)
          {
            success: true,
            event: { id: event.id, title: event.title, platform: event.platform,
                     scheduled_for: event.scheduled_for, status: event.status, updated_at: event.updated_at }
          }
        else
          { success: false, errors: event.errors.full_messages }
        end
      end
    end
  end
end
