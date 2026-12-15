# frozen_string_literal: true

class YoutubeProcessingJob < ApplicationJob
  queue_as :publishing

  def perform(id)
    event = CalendarEvent.find_by(id: id, platform: "youtube", status: :processing)
    return unless event

    Social::Publishers::Youtube.new(event).poll
  rescue Social::PublishError => e
    Social::Publisher.new(event).fail!(e.message, from: :processing, code: "processing_failed")
  end
end
