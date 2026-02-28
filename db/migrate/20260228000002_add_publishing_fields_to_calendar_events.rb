# frozen_string_literal: true

class AddPublishingFieldsToCalendarEvents < ActiveRecord::Migration[8.0]
  def change
    add_reference :calendar_events, :integration, type: :uuid, foreign_key: true, null: true unless column_exists?(:calendar_events, :integration_id)
    add_column :calendar_events, :author_type, :string unless column_exists?(:calendar_events, :author_type)
    add_column :calendar_events, :linkedin_post_id, :string unless column_exists?(:calendar_events, :linkedin_post_id)
  end
end
