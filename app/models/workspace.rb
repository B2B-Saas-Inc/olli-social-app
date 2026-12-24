class Workspace < ApplicationRecord
  include Auditable

  # Associations
  belongs_to :owner, class_name: "User", inverse_of: :owned_workspaces

  has_one_attached :logo_attachment

  has_many :workspace_memberships, dependent: :destroy
  has_many :members, through: :workspace_memberships, source: :user

  has_many :workspace_invitations, dependent: :destroy

  # Associations are destroyed in the order declared here. These rows have
  # foreign keys to campaigns or assets, so they go first.
  has_many :tracked_profiles, dependent: :destroy
  has_many :mention_profiles, dependent: :delete_all
  has_many :compose_prompts, dependent: :destroy
  has_many :rss_feeds, dependent: :destroy
  has_many :rss_feed_items, dependent: :destroy

  has_many :teams, dependent: :destroy
  has_many :campaigns, dependent: :destroy
  has_many :drafts, dependent: :destroy
  has_many :assets, dependent: :destroy
  has_many :studio_templates, dependent: :destroy
  has_many :figma_connections, dependent: :destroy
  has_many :brand_fonts, dependent: :destroy
  has_many :calendar_events, dependent: :destroy
  # Link in bio first (its items own short links), then clicks, links and domains: a domain refuses to
  # go while links use it.
  has_many :bio_page_views, dependent: :delete_all
  has_many :bio_items, dependent: :delete_all
  has_many :bio_pages, dependent: :delete_all
  has_many :short_link_clicks, dependent: :delete_all
  has_many :short_links, dependent: :delete_all
  has_many :short_link_domains, dependent: :destroy
  has_many :social_accounts, dependent: :destroy
  has_many :webhook_endpoints, dependent: :destroy
  has_many :integrations, dependent: :destroy
  has_many :slack_channel_links, dependent: :delete_all
  has_many :notifications, dependent: :destroy
  has_many :notification_preferences, dependent: :destroy
  has_many :feature_flag_overrides, dependent: :destroy

  has_many :amplification_posts, dependent: :destroy
  has_many :feed_items, dependent: :destroy
  has_many :posting_windows, dependent: :destroy
  has_many :automations, dependent: :destroy
  has_many :automation_runs, dependent: :delete_all
  has_many :comment_campaigns, dependent: :destroy
  has_many :amplification_actions, dependent: :delete_all
  has_many :extension_analytics_snapshots, dependent: :destroy

  has_many :extension_tokens, dependent: :destroy

  has_one :workspace_subscription, dependent: :destroy
  has_one :subscription_plan, through: :workspace_subscription
  has_one :usage_quota, dependent: :destroy
  has_one :domain_verification, dependent: :destroy

  has_many :invoices, dependent: :destroy
  has_many :billing_events, dependent: :destroy
  has_many :feature_usages, dependent: :destroy

  has_many :pixel_configs, dependent: :destroy
  has_many :page_views, dependent: :destroy
  has_many :visitor_sessions, dependent: :destroy
  has_many :ai_usage_logs, dependent: :destroy
  has_many :ai_conversations, dependent: :destroy
  has_many :agent_runs, dependent: :delete_all
  has_many :context_entries, dependent: :delete_all

  has_many :incentive_rewards, dependent: :destroy
  has_many :point_redemptions, dependent: :destroy
  has_many :user_point_balances, dependent: :destroy
  has_many :point_entries, dependent: :delete_all
  has_many :writing_samples, dependent: :destroy
  has_many :follower_snapshots, dependent: :destroy
  has_many :user_streaks, dependent: :destroy
  has_many :goals, dependent: :delete_all
  has_many :user_achievements, dependent: :destroy

  has_many :onboarding_states, dependent: :destroy
  has_many :checklist_items, dependent: :destroy
  has_many :support_tickets, dependent: :destroy

  has_many :icps, dependent: :destroy
  has_many :industries, dependent: :destroy
  has_many :products, dependent: :destroy

  has_many :recurrence_series, dependent: :destroy

  # Validations
  validates :name, presence: true, length: { minimum: 2, maximum: 100 }
  validates :slug, presence: true, uniqueness: { case_sensitive: false },
                   format: { with: /\A[a-z0-9][a-z0-9-]*[a-z0-9]\z/, message: "must be lowercase alphanumeric with hyphens" },
                   length: { minimum: 3, maximum: 63 }
  validates :domain, uniqueness: { case_sensitive: false }, allow_nil: true
  validates :health_score, numericality: { in: 0..100 }, allow_nil: true
  validates :time_zone, inclusion: { in: ->(_) { TZInfo::Timezone.all_identifiers }, message: "is not a known time zone" }

  # Callbacks
  # When the points ledger began for this workspace (see Points::Ledger).
  attribute :points_started_at, :datetime, default: -> { Time.current }

  before_validation :generate_slug, on: :create
  before_validation :normalize_domain
  before_save :reset_domain_verification_if_domain_changed
  # Agents read the AI settings from the context store (see ContextStore::Sync).
  after_update_commit -> { ContextStore::SyncJob.perform_later(id) }, if: :saved_change_to_settings?

  # Scopes
  scope :active, -> { where(suspended_at: nil) }
  scope :suspended, -> { where.not(suspended_at: nil) }
  scope :search_by_name, ->(query) { where("name ILIKE ?", "%#{sanitize_sql_like(query)}%") }
  scope :with_domain, -> { where.not(domain: nil) }

  # Methods
  # The workspace's clock. Posting windows, goal weeks and streaks follow it.
  def tz
    ActiveSupport::TimeZone[time_zone.presence || "UTC"] || ActiveSupport::TimeZone["UTC"]
  end

  def suspended?
    suspended_at.present?
  end

  def active?
    !suspended?
  end

  def admin_members
    members.joins(:workspace_memberships)
           .where(workspace_memberships: { workspace_id: id, role: :admin, status: :active })
  end

  def active_member_count
    workspace_memberships.where(status: :active).count
  end

  def current_plan
    workspace_subscription&.subscription_plan
  end

  private

  def normalize_domain
    self.domain = nil if domain.blank?
  end

  def reset_domain_verification_if_domain_changed
    return unless domain_changed?

    self.domain_verified = false
    self.domain_verified_at = nil
    domain_verification&.destroy
  end

  def generate_slug
    return if slug.present?

    base_slug = name.parameterize
    self.slug = base_slug

    counter = 1
    while Workspace.exists?(slug: slug)
      self.slug = "#{base_slug}-#{counter}"
      counter += 1
    end
  end
end
