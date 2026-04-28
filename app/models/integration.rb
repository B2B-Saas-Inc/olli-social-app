# frozen_string_literal: true

# Integration represents a connected third-party platform (LinkedIn, Slack, etc.)
# for a workspace. OAuth tokens are encrypted at rest using attr_encrypted with
# AES-256-GCM. The encryption key is loaded from the ENCRYPTION_KEY environment
# variable, which is validated at boot by config/initializers/encryption_key.rb.
class Integration < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  belongs_to :user

  # Encryption key for OAuth tokens. ENV.fetch will raise KeyError if the
  # variable is not set, providing a fail-fast mechanism in addition to
  # the boot-time initializer check.
  ENCRYPTION_KEY = ENV.fetch("ENCRYPTION_KEY")

  # Encrypt access_token and refresh_token at rest using AES-256-GCM.
  # These tokens grant access to third-party APIs on behalf of the user
  # and must never be stored in plaintext.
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

  # Check if the OAuth access token has expired.
  def token_expired?
    token_expires_at.present? && token_expires_at < Time.current
  end

  # Check if the OAuth access token will expire within 5 minutes.
  def token_expires_soon?
    token_expires_at.present? && token_expires_at < 5.minutes.from_now
  end
end
