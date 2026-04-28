# frozen_string_literal: true

class Campaign < ApplicationRecord
  include WorkspaceScoped
  include Auditable
  include TextSanitizable

  # Sanitize user-supplied text fields to strip HTML tags before persistence.
  sanitize_fields :title, :description, :purpose

  belongs_to :creator, class_name: "User", foreign_key: :created_by_id, inverse_of: :campaigns_created

  has_many :campaign_assignments, dependent: :destroy
  has_many :assigned_users, through: :campaign_assignments, source: :user

  has_many :campaign_teams, dependent: :destroy
  has_many :teams, through: :campaign_teams

  has_many :campaign_icps, dependent: :destroy
  has_many :icps, through: :campaign_icps

  has_many :campaign_industries, dependent: :destroy
  has_many :industries, through: :campaign_industries

  has_many :campaign_products, dependent: :destroy
  has_many :products, through: :campaign_products

  has_many :campaign_rss_feeds, dependent: :destroy
  has_many :rss_feeds, through: :campaign_rss_feeds

  has_many :drafts, dependent: :nullify
  has_many :calendar_events, dependent: :nullify

  # Enums
  enum :status, { draft: 0, active: 1, completed: 2, archived: 3 }, prefix: true

  # Validations
  validates :title, presence: true, length: { maximum: 255 }

  # Scopes
  scope :active_campaigns, -> { where(status: :active) }
  scope :by_status, ->(status) { where(status: status) if status.present? }
  scope :for_team, ->(team_id) { joins(:campaign_teams).where(campaign_teams: { team_id: team_id }) if team_id.present? }
  scope :search_by_title, ->(query) { where("title ILIKE ?", "%#{sanitize_sql_like(query)}%") }
end
