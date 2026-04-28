# frozen_string_literal: true

class Industry < ApplicationRecord
include WorkspaceScoped

belongs_to :creator, class_name: "User", foreign_key: :created_by_id, inverse_of: false

has_many :campaign_industries, dependent: :destroy
has_many :campaigns, through: :campaign_industries

# Validations
validates :name, presence: true, length: { maximum: 100 }
validates :name, uniqueness: { scope: :workspace_id }
validates :description, length: { maximum: 500 }, allow_blank: true

# Scopes
scope :search_by_name, ->(query) { where("name ILIKE ?", "%#{sanitize_sql_like(query)}%") }
end

