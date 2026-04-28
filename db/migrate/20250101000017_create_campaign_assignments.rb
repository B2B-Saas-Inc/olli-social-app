# frozen_string_literal: true

class CreateCampaignAssignments < ActiveRecord::Migration[8.0]
def change
create_table :campaign_assignments, id: :uuid do |t|
t.references :campaign, null: false, foreign_key: true, type: :uuid
t.references :user, null: false, foreign_key: true, type: :uuid

  t.datetime :created_at, null: false  
end

add_index :campaign_assignments, [:campaign_id, :user_id], unique: true  
end
end

