# frozen_string_literal: true

class Product < ApplicationRecord
include WorkspaceScoped
include Auditable

belongs_to :creator, class_name: "User", foreign_key: :created_by_id, inverse_of: false

has_many :product_memberships, dependent: :destroy
has_many :members, through: :product_memberships, source: :user
has_many :campaign_products, dependent: :destroy
has_many :campaigns, through: :campaign_products

# Validations
validates :name, presence: true, length: { maximum: 200 }

# Scopes
scope :search_by_name, ->(query) { where("name ILIKE ?", "%#{sanitize_sql_like(query)}%") }
end

