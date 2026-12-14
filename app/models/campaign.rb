# frozen_string_literal: true

class Campaign < ApplicationRecord
  include WorkspaceScoped
  include Auditable
  include AnnouncesActivity

  announces_activity created: "campaign_updated", updated: "campaign_updated", destroyed: "campaign_deleted"

  # The author's account may since have been deleted.
  belongs_to :creator, class_name: "User", foreign_key: :created_by_id, inverse_of: :campaigns_created, optional: true
  validates :creator, presence: true, on: :create

  has_many :campaign_assignments, dependent: :destroy
  has_many :assigned_users, through: :campaign_assignments, source: :user

  has_many :campaign_teams, dependent: :destroy
  has_many :teams, through: :campaign_teams

  has_many :campaign_products, dependent: :destroy
  has_many :products, through: :campaign_products

  has_many :drafts, dependent: :nullify
  has_many :calendar_events, dependent: :nullify
  has_many :tracked_profiles, dependent: :nullify
  # Prompts are written by users, so they outlive the campaign and become general workspace prompts.
  has_many :compose_prompts, dependent: :nullify

  has_many :campaign_icps, dependent: :destroy
  has_many :icps, through: :campaign_icps

  has_many :campaign_industries, dependent: :destroy
  has_many :industries, through: :campaign_industries

  has_many :campaign_rss_feeds, dependent: :destroy
  has_many :rss_feeds, through: :campaign_rss_feeds

  # Enums
  enum :purpose, { awareness: 0, conversion: 1, engagement: 2, nurture: 3 }, prefix: true
  enum :status, { draft: 0, active: 1, completed: 2, archived: 3 }, prefix: true
  enum :campaign_length_type, {
    evergreen: 0,
    custom: 1,
    end_of_week: 2,
    end_of_month: 3,
    end_of_quarter: 4,
    end_of_year: 5,
    days: 6
  }, prefix: :length

  # Validations
  validates :title, presence: true, length: { maximum: 200 }
  validates :status, presence: true
  validate :end_date_after_start_date
  # Checked here so that every way of activating a campaign is covered.
  validate :within_active_campaign_limit, if: :becoming_active?

  # Scopes
  scope :active_campaigns, -> { where(status: :active) }
  scope :by_status, ->(status) { where(status: status) }
  scope :assigned_to, ->(user) { joins(:campaign_assignments).where(campaign_assignments: { user_id: user.id }) }
  scope :for_team, ->(team_id) { joins(:campaign_teams).where(campaign_teams: { team_id: team_id }) }
  scope :upcoming, -> { where("start_date > ?", Date.current) }
  scope :current, -> { where("start_date <= ? AND (end_date IS NULL OR end_date >= ?)", Date.current, Date.current) }

  # Constants
  SNIPPET_VAR_REGEX = /\{\{\s*([^}]+?)\s*\}\}/

  # Class Methods
  def self.extract_variables(text)
    text.to_s.scan(SNIPPET_VAR_REGEX).flatten.uniq
  end

  # The linked records of the campaign's own workspace. Links written before
  # they were checked may point elsewhere, and must not be shown or used.
  def workspace_teams = in_own_workspace(teams)
  def workspace_products = in_own_workspace(products)
  def workspace_icps = in_own_workspace(icps)
  def workspace_industries = in_own_workspace(industries)

  # The active workspace members on this campaign: the members of its teams and
  # anyone assigned directly through the API, each counted once.
  def member_ids
    own_team_ids = Team.where(workspace_id: workspace_id, id: campaign_teams.select(:team_id)).select(:id)
    team_member_ids = TeamMembership.where(team_id: own_team_ids).select(:user_id)
    active = WorkspaceMembership.active_members.where(workspace_id: workspace_id)
    active.where(user_id: campaign_assignments.select(:user_id))
          .or(active.where(user_id: team_member_ids))
          .distinct
          .pluck(:user_id)
  end

  # Saves a new campaign together with its team, if one is named, or neither.
  def save_with_team(team_id)
    self.class.transaction do
      save!
      campaign_teams.create!(team_id: team_id) if team_id.present?
    end
    true
  rescue ActiveRecord::RecordInvalid => e
    errors.merge!(e.record.errors) unless e.record == self
    false
  end

  private

  def in_own_workspace(records)
    records.select { |record| record.workspace_id == workspace_id }
  end

  # Campaigns already active stay editable in a workspace over its limit.
  def becoming_active?
    workspace.present? && status_active? && (new_record? || status_changed?)
  end

  def within_active_campaign_limit
    # Locked until the save commits, so two activations cannot both take the last place.
    Workspace.where(id: workspace_id).lock("FOR NO KEY UPDATE").pick(:id)
    UsageEnforcementService.new(workspace).check_campaign_limit!
  rescue UsageEnforcementService::CampaignLimitError => e
    errors.add(:base, e.message)
  end

  def end_date_after_start_date
    return unless start_date.present? && end_date.present?

    errors.add(:end_date, "must be after start date") if end_date < start_date
  end
end
