# frozen_string_literal: true

module Feed
  # Adds a published post to the Feed (spec 12.1). Run after the post is live,
  # so a Feed failure can never turn a published post into a failed one.
  class SyncPostJob < ApplicationJob
    queue_as :default

    def perform(calendar_event_id)
      event = CalendarEvent.find_by(id: calendar_event_id)
      return unless event

      Feed::Items.new(workspace: event.workspace).sync_post!(event)
    end
  end
end
