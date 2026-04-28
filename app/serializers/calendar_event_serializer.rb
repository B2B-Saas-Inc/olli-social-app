# frozen_string_literal: true

class CalendarEventSerializer
  include JSONAPI::Serializer

  attributes :title, :content, :platform, :scheduled_for,
             :status, :created_at, :updated_at

  attributes :recurrence_series_id, :occurrence_index

  attribute :recurrence do |event|
    next nil unless event.recurrence_series

    {
      frequency:   event.recurrence_series.frequency,
      interval:    event.recurrence_series.interval,
      end_type:    event.recurrence_series.end_type,
      occurrences: event.recurrence_series.occurrences,
      ends_on:     event.recurrence_series.ends_on&.iso8601
    }
  end

  # Inline user attributes so the frontend unwrapResource helper can access them
  attribute :creator do |event|
    next unless event.user
    { id: event.user.id, email: event.user.email, display_name: event.user.display_name, photo_url: event.user.photo_url }
  end

  attribute :assigned_to do |event|
    next unless event.assigned_to
    { id: event.assigned_to.id, email: event.assigned_to.email, display_name: event.assigned_to.display_name, photo_url: event.assigned_to.photo_url }
  end

  belongs_to :campaign, serializer: CampaignSerializer
end

