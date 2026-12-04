# frozen_string_literal: true

# Model: ExtensionToken
# Represents a Chrome extension authentication token for a user/workspace pair.
# Tokens are generated on creation and can be revoked by setting expires_at.
# Only a SHA-256 digest is stored: the token itself is available as `raw_token`
# on the object that created it, and nowhere afterwards.
class ExtensionToken < ApplicationRecord
  # Emptied by HashExtensionTokens; to be dropped.
  self.ignored_columns += ["token"]

  belongs_to :user
  belongs_to :workspace

  has_many :extension_analytics_snapshots, dependent: :destroy

  attr_reader :raw_token

  before_create :generate_token
  before_create :set_expiry

  scope :active, -> { where("expires_at > ?", Time.current) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }

  # The unexpired token a client presented, or nil.
  def self.authenticate(raw_token)
    return unless raw_token.is_a?(String) && raw_token.present?

    active.find_by(token_digest: digest(raw_token))
  end

  # Tokens are random UUIDs, so an unsalted fast hash cannot be searched.
  def self.digest(raw_token)
    Digest::SHA256.hexdigest(raw_token)
  end

  def active?
    expires_at > Time.current
  end

  def expired?
    expires_at <= Time.current
  end

  def touch_last_used!
    update_column(:last_used_at, Time.current)
  end

  private

  def generate_token
    @raw_token = SecureRandom.uuid
    self.token_digest = self.class.digest(@raw_token)
  end

  def set_expiry
    # Tokens expire after 1 year by default; users can revoke/regenerate anytime
    self.expires_at ||= 1.year.from_now
  end
end
