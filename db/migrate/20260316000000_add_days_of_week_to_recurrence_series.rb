# frozen_string_literal: true

class AddDaysOfWeekToRecurrenceSeries < ActiveRecord::Migration[8.1]
  def change
    add_column :recurrence_series, :days_of_week, :integer, array: true, default: []
  end
end
