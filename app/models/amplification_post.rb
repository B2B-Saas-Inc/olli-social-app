# frozen_string_literal: true

class AmplificationPost < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  # The author's account may since have been deleted.
  belongs_to :submitted_by, class_name: "User", optional: true
  has_many :amplification_participants, dependent: :destroy
  has_many :participants, through: :amplification_participants, source: :user

  PLATFORMS = %w[linkedin twitter facebook instagram].freeze

  # Validations
  validates :original_post_id, presence: true
  validates :platform, presence: true, inclusion: { in: PLATFORMS }
  validates :submitted_by_id, presence: true, on: :create

  # Scopes
  scope :by_platform, ->(platform) { where(platform: platform) }
  scope :recent, -> { order(created_at: :desc) }
  scope :submitted_by_user, ->(user_id) { where(submitted_by_id: user_id) }
  scope :participated_by, lambda { |user_id|
    joins(:amplification_participants).where(amplification_participants: { user_id: user_id })
  }

  # Methods
  def participant_count
    amplification_participants.count
  end

  def user_participated?(user)
    amplification_participants.exists?(user_id: user.id)
  end
end
