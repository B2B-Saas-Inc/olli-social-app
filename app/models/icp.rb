# frozen_string_literal: true

class ICP < ApplicationRecord
include WorkspaceScoped
include Auditable

belongs_to :creator, class_name: "User", foreign_key: :created_by_id, inverse_of: false

has_many :campaign_icps, dependent: :destroy
has_many :campaigns, through: :campaign_icps

# Validations
validates :name, presence: true, length: { maximum: 100 }
validates :description, length: { maximum: 500 }, allow_blank: true

# Scopes
scope :search_by_name, ->(query) { where("name ILIKE ?", "%#{sanitize_sql_like(query)}%") }
end

