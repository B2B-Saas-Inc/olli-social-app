# frozen_string_literal: true

class Team < ApplicationRecord
include WorkspaceScoped
include Auditable

belongs_to :creator, class_name: "User", foreign_key: :created_by_id, inverse_of: false

has_many :team_memberships, dependent: :destroy
has_many :members, through: :team_memberships, source: :user
has_many :campaigns, dependent: :nullify

# Validations
validates :name, presence: true, length: { maximum: 100 }
validates :name, uniqueness: { scope: :workspace_id, message: "already exists in this workspace" }

# Scopes
scope :search_by_name, ->(query) { where("name ILIKE ?", "%#{sanitize_sql_like(query)}%") }
end

