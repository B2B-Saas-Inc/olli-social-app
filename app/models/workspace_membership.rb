class WorkspaceMembership < ApplicationRecord
  include Auditable
  include AnnouncesActivity

  announces_activity created: "member_joined", updated: "member_updated", destroyed: "member_removed"

  belongs_to :user
  belongs_to :workspace
  belongs_to :inviter, class_name: "User", foreign_key: :invited_by_id, optional: true, inverse_of: false

  # Enums
  enum :role, { admin: 0, member: 1, influencer: 2, vip: 3 }, prefix: true
  enum :status, { active: 0, inactive: 1, pending: 2 }, prefix: true

  # Validations
  validates :user_id, uniqueness: { scope: :workspace_id, message: "is already a member of this workspace" }
  validates :role, presence: true
  validates :status, presence: true

  # Scopes
  scope :active_members, -> { where(status: :active) }
  scope :admins, -> { where(role: :admin) }
  scope :for_workspace, ->(workspace_id) { where(workspace_id: workspace_id) }

  # Callbacks
  before_create :set_joined_at
  after_commit :release_seat, on: %i[update destroy], if: :seat_freed?

  # Pages with a side column that a person can hide (spec 4.3).
  SIDE_COLUMN_PAGES = %w[dashboard compose analytics feed automations goals calendar].freeze

  # Raised when a preference change cannot be kept. The message says why.
  class InvalidPreference < StandardError; end

  CALENDAR_WEEK_DEFAULTS = { "weekdays_only" => false, "start_hour" => nil, "end_hour" => nil }.freeze

  # The calendar week view's settings, with defaults for what was never set.
  def self.calendar_week_from(prefs)
    CALENDAR_WEEK_DEFAULTS.merge((prefs || {})["calendar_week"].to_h.slice(*CALENDAR_WEEK_DEFAULTS.keys))
  end

  # Merges a change into this person's interface preferences. Unknown keys and
  # pages are ignored. Written without callbacks: a preference is not a change
  # to the membership that other members should hear about.
  def merge_ui_preferences!(changes)
    changes = changes.to_h.stringify_keys
    prefs = (ui_preferences || {}).deep_dup
    prefs["sidebar_collapsed"] = ActiveModel::Type::Boolean.new.cast(changes["sidebar_collapsed"]) if changes.key?("sidebar_collapsed")
    prefs["underline_cliches"] = ActiveModel::Type::Boolean.new.cast(changes["underline_cliches"]) if changes.key?("underline_cliches")
    if changes["side_column_hidden"].respond_to?(:to_h)
      hidden = (prefs["side_column_hidden"] || {}).dup
      changes["side_column_hidden"].to_h.each do |page, value|
        next unless SIDE_COLUMN_PAGES.include?(page.to_s)

        hidden[page.to_s] = ActiveModel::Type::Boolean.new.cast(value)
      end
      prefs["side_column_hidden"] = hidden
    end
    prefs["calendar_week"] = merged_calendar_week(prefs, changes["calendar_week"]) if changes["calendar_week"].respond_to?(:to_h)
    update_columns(ui_preferences: prefs)
    prefs
  end

  private

  # Only the keys sent change. start_hour is 0 to 23 and end_hour 1 to 24 (or
  # null for the automatic range); when both are set the day must run forward.
  def merged_calendar_week(prefs, change)
    week = self.class.calendar_week_from(prefs)
    change = change.to_h.stringify_keys
    week["weekdays_only"] = calendar_flag(change["weekdays_only"]) if change.key?("weekdays_only")
    week["start_hour"] = calendar_hour(change["start_hour"], "start_hour", 0..23) if change.key?("start_hour")
    week["end_hour"] = calendar_hour(change["end_hour"], "end_hour", 1..24) if change.key?("end_hour")
    if week["start_hour"] && week["end_hour"] && week["start_hour"] >= week["end_hour"]
      raise InvalidPreference, "The calendar's start hour must be earlier than its end hour."
    end

    week
  end

  def calendar_flag(value)
    return value if [true, false].include?(value)

    cast = { "true" => true, "false" => false }[value.to_s.downcase]
    raise InvalidPreference, "weekdays_only must be true or false." if cast.nil?

    cast
  end

  def calendar_hour(value, name, range)
    return if value.nil? || value == ""

    hour = value.is_a?(Integer) ? value : (Integer(value.to_s, 10) if value.to_s.match?(/\A\d+\z/))
    return hour if hour && range.cover?(hour)

    raise InvalidPreference, "#{name} must be a whole number from #{range.min} to #{range.max}, or null for the automatic range."
  end

  # An active member who leaves or is deactivated frees a seat that Stripe may
  # still bill for.
  def seat_freed?
    return status_active? if destroyed?

    saved_change_to_status? && status_before_last_save == "active"
  end

  def release_seat
    ReleaseSeatsJob.perform_later(workspace_id)
  end

  def set_joined_at
    self.joined_at ||= Time.current if status_active?
  end
end
