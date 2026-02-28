class AddDescriptionToIcps < ActiveRecord::Migration[8.0]
  def change
    add_column :icps, :description, :text
  end
end
