# frozen_string_literal: true

class AddSourceUrlToAssets < ActiveRecord::Migration[8.1]
  def change
    add_column :assets, :source_url, :string
  end
end
