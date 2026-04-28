# frozen_string_literal: true

class ExtensionToken < ApplicationRecord
  belongs_to :user
  belongs_to :workspace

  has_many :extension_analytics_snapshots, dependent: :destroy

  before_create :generate_token
  before_create :set_expiry

  scope :active, -> { where("expires_at > ?", Time.current) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }

  def expired?
    expires_at <= Time.current
  end

  def touch_last_used!
    update_column(:last_used_at, Time.current)
  end

  private

  def generate_token
    self.token = SecureRandom.uuid
  end

  def set_expiry
    # Tokens expire after 1 year by default; users can revoke/regenerate anytime
    self.expires_at ||= 1.year.from_now
  end
end
