class OAuthToken < ApplicationRecord
include Auditable

belongs_to :user

ENCRYPTION_KEY = ENV.fetch("ENCRYPTION_KEY", "0" * 32)

attr_encrypted :access_token, key: ENCRYPTION_KEY, algorithm: "aes-256-gcm"
attr_encrypted :refresh_token, key: ENCRYPTION_KEY, algorithm: "aes-256-gcm"

# Validations
validates :provider, presence: true
validates :uid, presence: true
validates :provider, uniqueness: { scope: :user_id }
validates :uid, uniqueness: { scope: :provider }

# OAuthToken stores OAuth credentials for authentication providers (e.g., Google).
# Access and refresh tokens are encrypted at rest using attr_encrypted with
# AES-256-GCM. The encryption key is loaded from the ENCRYPTION_KEY environment
# variable, which is validated at boot by config/initializers/encryption_key.rb.
class OAuthToken < ApplicationRecord
include Auditable
# Scopes
scope :for_provider, ->(provider) { where(provider: provider) }
scope :expired, -> { where("expires_at < ?", Time.current) }
scope :active, -> { where("expires_at IS NULL OR expires_at > ?", Time.current) }

# Methods
def expired?
expires_at.present? && expires_at < Time.current
end

ENCRYPTION_KEY = ENV.fetch("ENCRYPTION_KEY", "0" * 32)


ENCRYPTION_KEY = ENV.fetch("ENCRYPTION_KEY", "0" * 32)

attr_encrypted :access_token, key: ENCRYPTION_KEY, algorithm: "aes-256-gcm"
attr_encrypted :refresh_token, key: ENCRYPTION_KEY, algorithm: "aes-256-gcm"

# Validations
validates :provider, presence: true
validates :uid, presence: true
validates :provider, uniqueness: { scope: :user_id }
validates :uid, uniqueness: { scope: :provider }

# Scopes
scope :for_provider, ->(provider) { where(provider: provider) }
scope :expired, -> { where("expires_at < ?", Time.current) }
scope :active, -> { where("expires_at IS NULL OR expires_at > ?", Time.current) }

# Methods
def expired?
expires_at.present? && expires_at < Time.current
end

def expires_soon?
expires_at.present? && expires_at < 5.minutes.from_now
end
end

