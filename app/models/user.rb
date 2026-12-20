class User < ApplicationRecord
  include Auditable

  # Devise modules
  devise :database_authenticatable, :registerable,
         :recoverable, :validatable,
         :confirmable, :trackable,
         :jwt_authenticatable, jwt_revocation_strategy: ::JwtDenylist

  # A cookie never signs anyone in: the API takes a bearer token or an API key.
  # Sign-in writes no user to the session (config/initializers/devise.rb), and
  # this refuses the session cookies issued while it did, which never expire.
  # :rememberable is left out above for the same reason.
  def self.serialize_from_session(*)
    nil
  end

  REMOVED_ACCOUNT_POST_ERROR = "The connected account for this post was removed. " \
                               "Choose another account and schedule it again.".freeze
  DELETED_REDEEMER_NOTE = "The account that asked for this was deleted.".freeze

  # Associations
  #
  # Deleting an account removes what is only about the person, and keeps what the
  # workspace or other people rely on without saying who it was. Admin audit logs
  # and owned workspaces refuse the deletion. A new foreign key to users needs one
  # of these here, or on_delete in the schema.
  has_many :workspace_memberships, dependent: :destroy
  has_many :workspaces, through: :workspace_memberships
  has_many :owned_workspaces, class_name: "Workspace", foreign_key: :owner_id, dependent: :restrict_with_error, inverse_of: :owner

  has_many :oauth_tokens, dependent: :destroy
  has_many :api_keys, dependent: :destroy
  has_many :agent_oauth_tokens, dependent: :delete_all
  has_many :agent_oauth_codes, dependent: :delete_all
  has_many :email_confirmation_tokens, dependent: :destroy

  has_many :campaigns_created, class_name: "Campaign", foreign_key: :created_by_id, dependent: :nullify, inverse_of: :creator
  has_many :rss_feeds_created, class_name: "RssFeed", foreign_key: :creator_id, dependent: :nullify, inverse_of: :creator
  has_many :campaign_assignments, dependent: :destroy
  has_many :assigned_campaigns, through: :campaign_assignments, source: :campaign

  has_many :drafts, dependent: :destroy
  has_many :calendar_events, dependent: :destroy
  has_many :assets_uploaded, class_name: "Asset", foreign_key: :uploaded_by_id, dependent: :nullify, inverse_of: :uploader
  has_many :brand_fonts_uploaded, class_name: "BrandFont", foreign_key: :uploaded_by_id, dependent: :nullify, inverse_of: :uploader
  has_many :integrations, dependent: :destroy
  has_many :figma_connections, dependent: :destroy
  has_many :social_accounts, dependent: :destroy
  has_many :notifications, dependent: :destroy
  has_many :onboarding_states, dependent: :destroy
  has_many :checklist_items, dependent: :destroy
  has_many :ai_usage_logs, dependent: :destroy
  has_many :ai_conversations, dependent: :destroy
  has_many :agent_runs, dependent: :nullify
  # Voice cards and rules about this person go with them; entries they wrote
  # or approved stay with the workspace.
  has_many :authored_context_entries, class_name: "ContextEntry", foreign_key: :author_id,
                                      inverse_of: :author, dependent: :delete_all
  has_many :created_context_entries, class_name: "ContextEntry", foreign_key: :created_by_id,
                                     inverse_of: :created_by, dependent: :nullify
  has_many :approved_context_entries, class_name: "ContextEntry", foreign_key: :approved_by_id,
                                      inverse_of: :approved_by, dependent: :nullify
  has_many :support_tickets, dependent: :destroy

  has_many :team_memberships, dependent: :destroy
  has_many :teams, through: :team_memberships

  has_many :referrals_made, class_name: "Referral", foreign_key: :referrer_id, dependent: :destroy, inverse_of: :referrer
  has_many :referral_received, class_name: "Referral", foreign_key: :referred_user_id, dependent: :destroy, inverse_of: :referred_user

  has_many :amplification_participants, dependent: :destroy
  has_many :amplification_actions, dependent: :delete_all

  has_many :extension_tokens, dependent: :destroy
  has_many :extension_analytics_snapshots, dependent: :delete_all

  has_many :user_streaks, dependent: :delete_all
  has_many :goals, dependent: :delete_all
  has_many :user_point_balances, dependent: :delete_all
  has_many :point_entries, dependent: :delete_all
  has_many :user_achievements, dependent: :delete_all
  has_many :writing_samples, dependent: :delete_all
  has_many :notification_preferences, dependent: :delete_all
  has_many :product_memberships, dependent: :delete_all

  # Shared records that outlive their author.
  with_options dependent: :nullify, inverse_of: false do
    has_many :teams_created, class_name: "Team", foreign_key: :created_by_id
    has_many :products_created, class_name: "Product", foreign_key: :created_by_id
    has_many :icps_created, class_name: "ICP", foreign_key: :created_by_id
    has_many :industries_created, class_name: "Industry", foreign_key: :created_by_id
    has_many :compose_prompts_created, class_name: "ComposePrompt", foreign_key: :created_by_id
    has_many :mention_profiles_created, class_name: "MentionProfile", foreign_key: :created_by_id
    has_many :amplification_posts_submitted, class_name: "AmplificationPost", foreign_key: :submitted_by_id
    has_many :tracked_profiles
    has_many :tracked_profiles_added, class_name: "TrackedProfile", foreign_key: :added_by_id
    has_many :workspace_invitations_sent, class_name: "WorkspaceInvitation", foreign_key: :invited_by_id
    has_many :calendar_events_assigned, class_name: "CalendarEvent", foreign_key: :assigned_to_id
    has_many :support_ticket_messages
    has_many :point_redemptions
    has_many :point_redemptions_approved, class_name: "PointRedemption", foreign_key: :approved_by_id
    has_many :feature_usages
  end

  has_many :admin_audit_logs, foreign_key: :admin_id, dependent: :restrict_with_error, inverse_of: :admin

  # Ahead of the associations above, while the user's rows can still be found.
  before_destroy :fail_posts_waiting_on_my_accounts, :reject_my_pending_redemptions, prepend: true
  # Agents read a member's instructions from each workspace's context store.
  after_update_commit :sync_agent_context, if: :saved_change_to_ai_instructions?

  belongs_to :referrer, class_name: "User", foreign_key: :referred_by_id, optional: true, inverse_of: :referrals_made

  # Validations
  validates :email, presence: true, uniqueness: { case_sensitive: false }
  validates :display_name, length: { maximum: 100 }, allow_blank: true
  # Both go into AI prompts. No allow_blank: that would let any amount of
  # whitespace through, and a maximum alone already accepts nil.
  validates :job_title, length: { maximum: 100 }
  validates :ai_instructions, length: { maximum: 5000 }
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

  # Whether the person may act in the workspace at all. An inactive or pending
  # membership row is not access; superadmins are not held to that.
  def may_act_in?(workspace)
    superadmin? || member_of?(workspace)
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

  def sync_agent_context
    workspace_memberships.active_members.pluck(:workspace_id).each { |id| ContextStore::SyncJob.perform_later(id) }
  end

  # Other people's posts scheduled to an account that goes with this user. Without
  # the account they would stay "scheduled" and never go out.
  def fail_posts_waiting_on_my_accounts
    accounts = SocialAccount.where(user_id: id).or(SocialAccount.where(integration_id: integrations.select(:id)))
    waiting = CalendarEvent.status_scheduled.where(social_account_id: accounts.select(:id)).where.not(user_id: id)
    workspace_ids = waiting.distinct.pluck(:workspace_id)
    waiting.update_all(status: :failed, publish_error: REMOVED_ACCOUNT_POST_ERROR, updated_at: Time.current)
    workspace_ids.each do |workspace_id|
      BroadcastService.announce_activity(workspace_id: workspace_id, event_type: "calendar_event_updated")
    end
  end

  def reject_my_pending_redemptions
    point_redemptions.pending.update_all(status: "rejected", admin_notes: DELETED_REDEEMER_NOTE,
                                         updated_at: Time.current)
  end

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
