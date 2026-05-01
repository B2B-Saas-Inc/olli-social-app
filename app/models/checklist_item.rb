class ChecklistItem < ApplicationRecord
  include WorkspaceScoped

  belongs_to :user

  # Validations
  validates :item_key, presence: true
  validates :item_key, uniqueness: { scope: %i[user_id workspace_id] }

  # Scopes
  scope :completed, -> { where.not(completed_at: nil) }
  scope :incomplete, -> { where(completed_at: nil) }
  scope :for_user, ->(user_id) { where(user_id: user_id) }

  # Methods
  def completed?
    completed_at.present?
  end

  def complete!
    update!(completed_at: Time.current) unless completed?
  end
end
