# frozen_string_literal: true

module Ai
  module AvatarTools
    # Cancels and deletes a scheduled calendar event.
    class DeleteCalendarEvent < BaseTool
      def self.definition
        {
          name: "delete_calendar_event",
          description: "Cancel and delete a scheduled calendar event/post.",
          parameters: {
            type: "object",
            properties: {
              event_id: { type: "string", description: "The calendar event UUID to delete" }
            },
            required: ["event_id"]
          }
        }
      end

      # Destroy the event and return a confirmation message.
      #
      # @param input [Hash] required: "event_id"
      # @return [Hash] :success and :message
      def call(input)
        event = workspace.calendar_events.find(input["event_id"])
        title = event.title
        scheduled = event.scheduled_for
        event.destroy!
        { success: true, message: "Calendar event '#{title}' (scheduled for #{scheduled}) deleted." }
      end
    end
  end
end
