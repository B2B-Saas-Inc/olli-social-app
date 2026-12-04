# frozen_string_literal: true

class RecurrenceSeries < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  FREQUENCIES = %w[daily weekly monthly].freeze
  END_TYPES   = %w[after_occurrences by_date never].freeze

  # dependent: :delete_all is intentional per spec (see design doc).
  # delete_all bypasses ALL ActiveRecord callbacks on CalendarEvent, not just Auditable.
  # CalendarEvent's only destroy callback announces the deletion to open apps, which
  # the after_destroy below does once for the series. Check any other added later.
  has_many :calendar_events, dependent: :delete_all

  after_destroy do
    BroadcastService.announce_activity(workspace_id: workspace_id, event_type: "calendar_event_deleted")
  end

  validates :frequency, inclusion: { in: FREQUENCIES }
  validates :end_type,  inclusion: { in: END_TYPES }
  validates :interval,  numericality: { only_integer: true, greater_than: 0 }

  validate :validate_days_of_week

  with_options if: -> { end_type == "after_occurrences" } do
    validates :occurrences, presence: true,
                            numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 365 }
    validates :ends_on, absence: true
  end

  with_options if: -> { end_type == "by_date" } do
    validates :ends_on,     presence: true
    validates :occurrences, absence: true
  end

  with_options if: -> { end_type == "never" } do
    validates :occurrences, absence: true
    validates :ends_on,     absence: true
  end

  private

  def validate_days_of_week
    return if days_of_week.blank?

    return if days_of_week.is_a?(Array) && days_of_week.all? { |d| d.is_a?(Integer) && d.between?(0, 6) }

    errors.add(:days_of_week, "values must each be between 0 (Sunday) and 6 (Saturday)")
  end
end
