class Integration < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  belongs_to :user

  ENCRYPTION_KEY = ENV.fetch("ENCRYPTION_KEY", "0" * 32)

  attr_encrypted :access_token, key: ENCRYPTION_KEY, algorithm: "aes-256-gcm"
  attr_encrypted :refresh_token, key: ENCRYPTION_KEY, algorithm: "aes-256-gcm"

  PLATFORMS = %w[linkedin twitter slack facebook instagram].freeze

  # Enums
  enum :status, { active: 0, inactive: 1, error: 2, pending: 3 }, prefix: true

  # Validations
  validates :platform, presence: true, inclusion: { in: PLATFORMS }
  validates :status, presence: true

  # Scopes
  scope :by_platform, ->(platform) { where(platform: platform) }
  scope :active_integrations, -> { where(status: :active) }
  scope :needs_refresh, -> { where("token_expires_at < ?", 5.minutes.from_now) }

  # Methods
  def token_expired?
    token_expires_at.present? && token_expires_at < Time.current
  end

  def token_expires_soon?
    token_expires_at.present? && token_expires_at < 5.minutes.from_now
  end
end
