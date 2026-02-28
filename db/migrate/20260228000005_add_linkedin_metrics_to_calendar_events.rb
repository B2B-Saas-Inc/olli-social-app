# frozen_string_literal: true

class AddLinkedinMetricsToCalendarEvents < ActiveRecord::Migration[7.2]
  def change
    add_column :calendar_events, :linkedin_metrics, :jsonb, default: {}
    add_index :calendar_events, :linkedin_post_id
  end
end
