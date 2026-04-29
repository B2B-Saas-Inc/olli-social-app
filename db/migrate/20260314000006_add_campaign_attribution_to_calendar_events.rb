# frozen_string_literal: true

class AddCampaignAttributionToCalendarEvents < ActiveRecord::Migration[8.0]
  def change
    unless column_exists?(:calendar_events, :campaign_id)
      add_column :calendar_events, :campaign_id, :uuid
      add_index :calendar_events, :campaign_id unless index_exists?(:calendar_events, :campaign_id)
      add_foreign_key :calendar_events, :campaigns, column: :campaign_id unless foreign_key_exists?(:calendar_events, :campaigns)
    end

    unless column_exists?(:calendar_events, :linkedin_post_urn)
      add_column :calendar_events, :linkedin_post_urn, :string
      add_index :calendar_events, :linkedin_post_urn unless index_exists?(:calendar_events, :linkedin_post_urn)
    end

    unless column_exists?(:calendar_events, :emv_value)
      add_column :calendar_events, :emv_value, :decimal, precision: 10, scale: 4
    end
  end
end
