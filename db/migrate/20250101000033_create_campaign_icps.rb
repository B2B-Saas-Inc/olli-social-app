# frozen_string_literal: true

class CreateCampaignIcps < ActiveRecord::Migration[8.0]
def change
create_table :campaign_icps, id: false do |t|
t.references :campaign, null: false, foreign_key: true, type: :uuid
t.references :icp, null: false, foreign_key: true, type: :uuid
end

add_index :campaign_icps, [:campaign_id, :icp_id], unique: true  
end
end

