# frozen_string_literal: true

# ExtensionToken authenticates the Olli Chrome extension for a specific
# user and workspace. Tokens are used instead of JWTs because the extension
# operates outside the normal browser session.
#
# SECURITY:
# - Tokens are stored as SHA-256 digests (never plaintext)
# - The raw token is only available once, immediately after creation
# - Authentication uses constant-time comparison via database digest lookup
# - Tokens expire after 1 year by default and can be revoked anytime
class ExtensionToken < ApplicationRecord
  belongs_to :user
  belongs_to :workspace

  has_many :extension_analytics_snapshots, dependent: :destroy

  # raw_token is a virtual attribute that holds the plaintext token
  # only during the create action. It is never persisted to the database.
  attr_accessor :raw_token

  before_create :generate_token_and_digest
  before_create :set_expiry

  scope :active, -> { where("expires_at > ?", Time.current) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }

  # Authenticate an extension token by its raw (plaintext) value.
  #
  # Computes the SHA-256 digest of the provided token and looks it up
  # in the database. This approach is secure because:
  # 1. Only the digest is stored, so a database breach doesn't expose tokens
  # 2. SHA-256 is a one-way hash, so digests cannot be reversed
  # 3. The database lookup is O(1) via the unique index on token_digest
  # 4. No timing information is leaked since we compare digests, not raw values
  #
  # @param raw_token [String] The plaintext token provided by the extension
  # @return [ExtensionToken, nil] The matching active token, or nil if not found
  def self.authenticate(raw_token)
    return nil if raw_token.blank?

    # Compute the digest of the provided token
    digest = Digest::SHA256.hexdigest(raw_token)

    # Look up by digest -- the unique index makes this efficient
    active.find_by(token_digest: digest)
  end

  # Check if this token has expired.
  def expired?
    expires_at <= Time.current
  end

  # Update the last_used_at timestamp without triggering callbacks.
  # Called on every successful authentication to track token usage.
  def touch_last_used!
    update_column(:last_used_at, Time.current)
  end

  private

  # Generate a new random token and compute its SHA-256 digest.
  # The raw token is stored in the virtual `raw_token` attribute so it
  # can be returned to the user once. Only the digest is persisted.
  def generate_token_and_digest
    self.raw_token = SecureRandom.uuid
    self.token_digest = Digest::SHA256.hexdigest(raw_token)
  end

  # Set a default expiry of 1 year for new tokens.
  # Users can revoke tokens at any time before expiry.
  def set_expiry
    self.expires_at ||= 1.year.from_now
  end
end
