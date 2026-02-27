class Campaign < ApplicationRecord
include WorkspaceScoped
include Auditable

belongs_to :creator, class_name: "User", foreign_key: :created_by_id, inverse_of: :campaigns_created
belongs_to :team, optional: true

has_many :campaign_assignments, dependent: :destroy
has_many :assigned_users, through: :campaign_assignments, source: :user

has_many :drafts, dependent: :nullify
has_many :calendar_events, dependent: :nullify

has_many :campaign_icps, dependent: :destroy
has_many :icps, through: :campaign_icps

has_many :campaign_industries, dependent: :destroy
has_many :industries, through: :campaign_industries

Enums
enum :purpose, { awareness: 0, conversion: 1, engagement: 2, other: 3 }, prefix: true
enum :status, { draft: 0, active: 1, completed: 2, archived: 3 }, prefix: true

Validations
validates :title, presence: true, length: { maximum: 200 }
validates :purpose, presence: true
validates :status, presence: true
validate :end_date_after_start_date

Scopes
scope :active_campaigns, -> { where(status: :active) }
scope :by_status, ->(status) { where(status: status) }
scope :assigned_to, ->(user) { joins(:campaign_assignments).where(campaign_assignments: { user_id: user.id }) }
scope :for_team, ->(team_id) { where(team_id: team_id) }
scope :upcoming, -> { where("start_date > ?", Date.current) }
scope :current, -> { where("start_date <= ? AND (end_date IS NULL OR end_date >= ?)", Date.current, Date.current) }

private

def end_date_after_start_date
return unless start_date.present? && end_date.present?
errors.add(:end_date, "must be after start date") if end_date < start_date
end
end

