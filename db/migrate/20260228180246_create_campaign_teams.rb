# frozen_string_literal: true

class CreateCampaignTeams < ActiveRecord::Migration[8.1]
  def change
    create_table :campaign_teams, id: :uuid do |t|
      t.references :campaign, null: false, foreign_key: true, type: :uuid
      t.references :team,     null: false, foreign_key: true, type: :uuid
      t.timestamps null: false
    end
    add_index :campaign_teams, [:campaign_id, :team_id], unique: true

    # Migrate existing team_id data
    reversible do |dir|
      dir.up do
        execute <<~SQL
          INSERT INTO campaign_teams (id, campaign_id, team_id, created_at, updated_at)
          SELECT gen_random_uuid(), id, team_id, NOW(), NOW()
          FROM campaigns
          WHERE team_id IS NOT NULL
        SQL
      end
    end

    remove_reference :campaigns, :team, foreign_key: true, type: :uuid
  end
end
