module Auditable
  extend ActiveSupport::Concern

  included do
    scope :recently_created, -> { order(created_at: :desc) }
    scope :recently_updated, -> { order(updated_at: :desc) }
    scope :created_between, lambda { |start_date, end_date|
      where(created_at: start_date..end_date)
    }
  end
end
