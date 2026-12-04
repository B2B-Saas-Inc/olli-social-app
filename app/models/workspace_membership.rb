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

  private

  def set_joined_at
    self.joined_at ||= Time.current if status_active?
  end
end
