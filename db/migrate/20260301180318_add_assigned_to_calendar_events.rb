# frozen_string_literal: true

class AddAssignedToCalendarEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :calendar_events, :assigned_to_id, :uuid
    add_index :calendar_events, :assigned_to_id
    add_foreign_key :calendar_events, :users, column: :assigned_to_id
  end
end
