class Team < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  # The author's account may since have been deleted.
  belongs_to :creator, class_name: "User", foreign_key: :created_by_id, inverse_of: false, optional: true
  validates :creator, presence: true, on: :create

  has_many :team_memberships, dependent: :destroy
  has_many :members, through: :team_memberships, source: :user

  # Campaigns link to teams through campaign_teams. Deleting a team removes the
  # links and keeps the campaigns.
  has_many :campaign_teams, dependent: :destroy
  has_many :campaigns, through: :campaign_teams

  # Validations
  validates :name, presence: true, length: { maximum: 100 }
  validates :name, uniqueness: { scope: :workspace_id, message: "already exists in this workspace" }

  # Scopes
  scope :search_by_name, ->(query) { where("name ILIKE ?", "%#{sanitize_sql_like(query)}%") }
end
