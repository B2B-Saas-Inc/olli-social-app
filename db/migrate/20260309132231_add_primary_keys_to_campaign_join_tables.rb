# frozen_string_literal: true

class AddPrimaryKeysToCampaignJoinTables < ActiveRecord::Migration[8.1]
  def up
    # campaign_icps: add UUID primary key and timestamps
    add_column :campaign_icps, :id, :uuid, default: -> { "gen_random_uuid()" }, null: false
    execute "ALTER TABLE campaign_icps ADD PRIMARY KEY (id)"
    add_timestamps :campaign_icps, default: -> { "CURRENT_TIMESTAMP" }, null: false

    # campaign_industries: add UUID primary key and timestamps
    add_column :campaign_industries, :id, :uuid, default: -> { "gen_random_uuid()" }, null: false
    execute "ALTER TABLE campaign_industries ADD PRIMARY KEY (id)"
    add_timestamps :campaign_industries, default: -> { "CURRENT_TIMESTAMP" }, null: false
  end

  def down
    remove_timestamps :campaign_industries
    execute "ALTER TABLE campaign_industries DROP CONSTRAINT campaign_industries_pkey"
    remove_column :campaign_industries, :id

    remove_timestamps :campaign_icps
    execute "ALTER TABLE campaign_icps DROP CONSTRAINT campaign_icps_pkey"
    remove_column :campaign_icps, :id
  end
end
