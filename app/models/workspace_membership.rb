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

  # Pages with a side column that a person can hide (spec 4.3).
  SIDE_COLUMN_PAGES = %w[dashboard compose analytics feed automations goals calendar].freeze

  # Merges a change into this person's interface preferences. Unknown keys and
  # pages are ignored. Written without callbacks: a preference is not a change
  # to the membership that other members should hear about.
  def merge_ui_preferences!(changes)
    changes = changes.to_h.stringify_keys
    prefs = (ui_preferences || {}).deep_dup
    prefs["sidebar_collapsed"] = ActiveModel::Type::Boolean.new.cast(changes["sidebar_collapsed"]) if changes.key?("sidebar_collapsed")
    if changes["side_column_hidden"].respond_to?(:to_h)
      hidden = (prefs["side_column_hidden"] || {}).dup
      changes["side_column_hidden"].to_h.each do |page, value|
        next unless SIDE_COLUMN_PAGES.include?(page.to_s)

        hidden[page.to_s] = ActiveModel::Type::Boolean.new.cast(value)
      end
      prefs["side_column_hidden"] = hidden
    end
    update_columns(ui_preferences: prefs)
    prefs
  end

  private

  def set_joined_at
    self.joined_at ||= Time.current if status_active?
  end
end
