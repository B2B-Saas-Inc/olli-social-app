# frozen_string_literal: true

# Model: ExtensionToken
# Represents a Chrome extension authentication token for a user/workspace pair.
# Tokens are generated on creation and can be revoked by setting expires_at.
# The raw token value is only available immediately after creation via `raw_token`.
class ExtensionToken < ApplicationRecord
  belongs_to :user
  belongs_to :workspace

  has_many :extension_analytics_snapshots, dependent: :destroy

  # The plaintext token is only available right after creation (before reload).
  # After that, only the persisted `token` column value is accessible.
  attr_reader :raw_token

  before_create :generate_token
  before_create :set_expiry

  scope :active, -> { where("expires_at > ?", Time.current) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }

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
    self.token = @raw_token
  end

  def set_expiry
    # Tokens expire after 1 year by default; users can revoke/regenerate anytime
    self.expires_at ||= 1.year.from_now
  end
end
