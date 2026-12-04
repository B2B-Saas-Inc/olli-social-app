class User < ApplicationRecord
  include Auditable

  # Devise modules
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :confirmable, :trackable,
         :jwt_authenticatable, jwt_revocation_strategy: ::JwtDenylist

  # Associations
  has_many :workspace_memberships, dependent: :destroy
  has_many :workspaces, through: :workspace_memberships
  has_many :owned_workspaces, class_name: "Workspace", foreign_key: :owner_id, dependent: :restrict_with_error, inverse_of: :owner

  has_many :oauth_tokens, dependent: :destroy
  has_many :api_keys, dependent: :destroy
  has_many :email_confirmation_tokens, dependent: :destroy

  has_many :campaigns_created, class_name: "Campaign", foreign_key: :created_by_id, dependent: :nullify, inverse_of: :creator
  has_many :rss_feeds_created, class_name: "RssFeed", foreign_key: :creator_id, dependent: :nullify, inverse_of: :creator
  has_many :campaign_assignments, dependent: :destroy
  has_many :assigned_campaigns, through: :campaign_assignments, source: :campaign

  has_many :drafts, dependent: :destroy
  has_many :calendar_events, dependent: :destroy
  has_many :assets_uploaded, class_name: "Asset", foreign_key: :uploaded_by_id, dependent: :nullify, inverse_of: :uploader
  has_many :integrations, dependent: :destroy
  has_many :social_accounts, dependent: :destroy
  has_many :notifications, dependent: :destroy
  has_many :onboarding_states, dependent: :destroy
  has_many :checklist_items, dependent: :destroy
  has_many :ai_usage_logs, dependent: :destroy
  has_many :ai_conversations, dependent: :destroy
  has_many :support_tickets, dependent: :destroy

  has_many :team_memberships, dependent: :destroy
  has_many :teams, through: :team_memberships

  has_many :referrals_made, class_name: "Referral", foreign_key: :referrer_id, dependent: :destroy, inverse_of: :referrer
  has_many :referral_received, class_name: "Referral", foreign_key: :referred_user_id, dependent: :destroy, inverse_of: :referred_user

  has_many :amplification_participants, dependent: :destroy

  has_many :extension_tokens, dependent: :destroy

  belongs_to :referrer, class_name: "User", foreign_key: :referred_by_id, optional: true, inverse_of: :referrals_made

  # Validations
  validates :email, presence: true, uniqueness: { case_sensitive: false }
  validates :display_name, length: { maximum: 100 }, allow_blank: true
  validates :uid, uniqueness: true, allow_nil: true
  validate :password_has_no_null_bytes

  # Scopes
  scope :confirmed, -> { where.not(confirmed_at: nil) }
  scope :superadmins, -> { where(superadmin: true) }
  scope :non_superadmins, -> { where(superadmin: false) }
  scope :search_by_email, ->(query) { where("email ILIKE ?", "%#{sanitize_sql_like(query)}%") }
  scope :search_by_name, ->(query) { where("display_name ILIKE ?", "%#{sanitize_sql_like(query)}%") }

  # Methods
  def admin_of?(workspace)
    workspace_memberships.exists?(workspace: workspace, role: :admin, status: :active)
  end

  def member_of?(workspace)
    workspace_memberships.exists?(workspace: workspace, status: :active)
  end

  def membership_for(workspace)
    workspace_memberships.find_by(workspace: workspace)
  end

  def role_in(workspace)
    membership_for(workspace)&.role
  end

  def full_name
    display_name.presence || email.split("@").first
  end

  # Devise compares here on sign-in.
  def valid_password?(password)
    super(bcrypt_safe(password))
  end

  protected

  # Devise hashes here when a password is assigned, which is also how paranoid
  # mode spends the time when no account has the email.
  def password_digest(password)
    super(bcrypt_safe(password))
  end

  private

  # bcrypt raises on a null byte. A random string in such a password's place
  # costs the same to hash, and leaves a digest that no password matches.
  def bcrypt_safe(password)
    null_byte?(password) ? SecureRandom.hex(32) : password
  end

  def null_byte?(password)
    password.to_s.include?("\0")
  end

  def password_has_no_null_bytes
    errors.add(:password, "cannot contain null bytes") if null_byte?(password)
  end
end
