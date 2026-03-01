# frozen_string_literal: true

class ProductMembership < ApplicationRecord
  belongs_to :product
  belongs_to :user

  # Validations
  validates :user_id, uniqueness: { scope: :product_id, message: "is already a member of this product" }

  # Delegate workspace for authorization convenience
  delegate :workspace, to: :product
end
