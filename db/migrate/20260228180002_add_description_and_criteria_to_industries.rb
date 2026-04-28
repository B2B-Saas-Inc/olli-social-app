class AddDescriptionAndCriteriaToIndustries < ActiveRecord::Migration[8.0]
  def change
    add_column :industries, :description, :text
    add_column :industries, :criteria, :jsonb, null: false, default: {}
  end
end
