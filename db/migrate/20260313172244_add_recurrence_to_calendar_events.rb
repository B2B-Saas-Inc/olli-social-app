# frozen_string_literal: true

class AddRecurrenceToCalendarEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :calendar_events, :recurrence_series_id, :uuid
    add_column :calendar_events, :occurrence_index, :integer

    add_foreign_key :calendar_events, :recurrence_series
    add_index :calendar_events, :recurrence_series_id
    add_index :calendar_events, [:recurrence_series_id, :occurrence_index],
              unique: true,
              where: "recurrence_series_id IS NOT NULL",
              name: "index_calendar_events_on_series_id_and_occurrence_index"
  end
end
