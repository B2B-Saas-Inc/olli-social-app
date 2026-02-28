# frozen_string_literal: true

class AddProductIdToCampaigns < ActiveRecord::Migration[8.0]
  def change
    unless column_exists?(:campaigns, :product_id)
      add_reference :campaigns, :product, foreign_key: true, null: true
    end
  end
end

