# frozen_string_literal: true

class RecurrenceSeries < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  FREQUENCIES = %w[daily weekly monthly].freeze
  END_TYPES   = %w[after_occurrences by_date].freeze

  # dependent: :delete_all is intentional per spec (see design doc).
  # delete_all bypasses ALL ActiveRecord callbacks on CalendarEvent, not just Auditable.
  # Verify that CalendarEvent has no before_destroy/after_destroy callbacks before keeping this.
  # As of implementation: CalendarEvent has no destroy callbacks.
  has_many :calendar_events, dependent: :delete_all

  validates :frequency, inclusion: { in: FREQUENCIES }
  validates :end_type,  inclusion: { in: END_TYPES }
  validates :interval,  numericality: { only_integer: true, greater_than: 0 }

  with_options if: -> { end_type == "after_occurrences" } do
    validates :occurrences, presence: true,
                            numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 365 }
    validates :ends_on, absence: true
  end

  with_options if: -> { end_type == "by_date" } do
    validates :ends_on,     presence: true
    validates :occurrences, absence: true
  end
end
