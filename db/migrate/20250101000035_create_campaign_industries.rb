# frozen_string_literal: true

class CreateCampaignIndustries < ActiveRecord::Migration[8.0]
def change
create_table :campaign_industries, id: false do |t|
t.references :campaign, null: false, foreign_key: true, type: :uuid
t.references :industry, null: false, foreign_key: true, type: :uuid
end

add_index :campaign_industries, [:campaign_id, :industry_id], unique: true  
end
end

