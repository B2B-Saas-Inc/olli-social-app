class AmplificationPost < ApplicationRecord
include WorkspaceScoped
include Auditable

has_many :amplification_participants, dependent: :destroy
has_many :participants, through: :amplification_participants, source: :user

PLATFORMS = %w[linkedin twitter facebook instagram].freeze

Validations
validates :original_post_id, presence: true
validates :platform, presence: true, inclusion: { in: PLATFORMS }

Scopes
scope :by_platform, ->(platform) { where(platform: platform) }
scope :recent, -> { order(created_at: :desc) }

Methods
def participant_count
amplification_participants.count
end
end

