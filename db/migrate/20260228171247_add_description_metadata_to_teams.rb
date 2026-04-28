class AddDescriptionMetadataToTeams < ActiveRecord::Migration[8.1]
  def change
    add_column :teams, :description, :text
    add_column :teams, :metadata, :jsonb, default: {}
  end
end
