# frozen_string_literal: true

class AddCampaignAttributionToCalendarEvents < ActiveRecord::Migration[8.0]
  def change
    add_column :calendar_events, :campaign_id, :bigint
    add_column :calendar_events, :linkedin_post_urn, :string
    add_column :calendar_events, :emv_value, :decimal, precision: 10, scale: 4

    add_index :calendar_events, :campaign_id
    add_index :calendar_events, :linkedin_post_urn
    add_foreign_key :calendar_events, :campaigns, column: :campaign_id
  end
end
