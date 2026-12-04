class Integration < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  belongs_to :user
  has_many :social_accounts, dependent: :destroy
  # Another member's calendar entries and the workspace's follower history stay.
  has_many :calendar_events, dependent: :nullify
  has_many :follower_snapshots, dependent: :nullify

  # The placeholder is for development and test only.
  ENCRYPTION_KEY = Rails.env.local? ? ENV.fetch("ENCRYPTION_KEY", "0" * 32) : ENV.fetch("ENCRYPTION_KEY")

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

  # The connection whose company page drives workspace-wide LinkedIn sync and
  # analytics. Prefers one with a selected company page, then the oldest, so a
  # teammate connecting a personal profile does not take it over.
  def self.primary_linkedin
    where(platform: "linkedin", status: :active)
      .order(Arel.sql("(platform_settings->>'selected_organization_id') IS NULL"), :connected_at, :created_at)
      .first
  end

  # Methods
  def disconnect!
    transaction do
      social_accounts.find_each { |account| account.update!(status: :inactive, access_token: nil) }
      update!(status: :inactive, access_token: nil, refresh_token: nil, token_expires_at: nil)
    end
  end

  def token_expired?
    token_expires_at.present? && token_expires_at < Time.current
  end

  def token_expires_soon?
    token_expires_at.present? && token_expires_at < 5.minutes.from_now
  end
end
