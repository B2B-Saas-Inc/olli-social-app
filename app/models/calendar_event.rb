# frozen_string_literal: true

class CalendarEvent < ApplicationRecord
include WorkspaceScoped
include Auditable

belongs_to :user                          # creator/owner
belongs_to :assigned_to, class_name: "User", optional: true  # optional assignee
belongs_to :campaign, optional: true
belongs_to :integration, optional: true
belongs_to :recurrence_series, optional: true

AUTHOR_TYPES = %w[personal organization].freeze
validates :author_type, inclusion: { in: AUTHOR_TYPES }, allow_nil: true

PLATFORMS = %w[linkedin twitter facebook instagram slack].freeze

# Enums
enum :status, { scheduled: 0, published: 1, failed: 2 }, prefix: true

# Validations
validates :title, presence: true, length: { maximum: 200 }
validates :scheduled_for, presence: true
validates :platform, inclusion: { in: PLATFORMS }, allow_blank: true

# Scopes
scope :upcoming, -> { where("scheduled_for > ?", Time.current).order(scheduled_for: :asc) }
scope :past, -> { where("scheduled_for <= ?", Time.current).order(scheduled_for: :desc) }
scope :by_platform, ->(platform) { where(platform: platform) }
scope :by_status, ->(status) { where(status: status) }
scope :in_range, ->(start_date, end_date) { where(scheduled_for: start_date..end_date) }
scope :by_user, ->(user_id) { where(user_id: user_id) }
end

