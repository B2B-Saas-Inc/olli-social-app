# frozen_string_literal: true

class AddFieldsToCampaigns < ActiveRecord::Migration[8.1]
  def change
    add_column :campaigns, :campaign_length_type, :integer, default: 0, null: false
    add_column :campaigns, :campaign_duration_days, :integer
    add_column :campaigns, :messaging_snippets, :jsonb, default: []
    add_column :campaigns, :platforms, :text, array: true, default: []
    add_column :campaigns, :tags, :text, array: true, default: []
  end
end
