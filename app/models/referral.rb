class Referral < ApplicationRecord
  include Auditable

  belongs_to :referrer, class_name: "User"
  belongs_to :referred_user, class_name: "User"

  # Enums
  enum :status, { pending: 0, completed: 1, rewarded: 2 }, prefix: true

  # Validations
  validates :referred_user_id, uniqueness: { scope: :referrer_id }
  validate :cannot_refer_self

  # Scopes
  scope :by_referrer, ->(user_id) { where(referrer_id: user_id) }
  scope :completed_or_rewarded, -> { where(status: %i[completed rewarded]) }

  # Methods
  def complete!
    update!(status: :completed)
  end

  def reward!
    update!(status: :rewarded, rewarded_at: Time.current)
  end

  private

  def cannot_refer_self
    errors.add(:base, "Cannot refer yourself") if referrer_id == referred_user_id
  end
end
