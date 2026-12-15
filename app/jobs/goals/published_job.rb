# frozen_string_literal: true

module Goals
  # Records a published post on its author's streak and goals (spec 9.2). Run
  # after the post is live, so the module flag check never delays publishing
  # and a failure here can never turn a published post into a failed one.
  class PublishedJob < ApplicationJob
    queue_as :default

    def perform(calendar_event_id)
      event = CalendarEvent.find_by(id: calendar_event_id)
      Goals::Published.call(event) if event
    end
  end
end
