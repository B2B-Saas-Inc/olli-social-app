# frozen_string_literal: true

# Post performance numbers for every network but LinkedIn, which keeps its own
# linkedin_metrics column. Production's schema has drifted from db/schema.rb
# before, so each step checks first.
class AddPostMetricsToCalendarEvents < ActiveRecord::Migration[8.1]
  def up
    add_column :calendar_events, :post_metrics, :jsonb, default: {}, null: false, if_not_exists: true
  end

  def down
    remove_column :calendar_events, :post_metrics, if_exists: true
  end
end
