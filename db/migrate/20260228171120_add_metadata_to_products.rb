# frozen_string_literal: true

class AddMetadataToProducts < ActiveRecord::Migration[8.1]
  def change
    add_column :products, :metadata, :jsonb, default: {}
  end
end
