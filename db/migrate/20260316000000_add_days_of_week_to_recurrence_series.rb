class AddDaysOfWeekToRecurrenceSeries < ActiveRecord::Migration[8.1]
  def change
    unless column_exists?(:recurrence_series, :days_of_week)
      add_column :recurrence_series, :days_of_week, :integer, array: true, default: []
    end
  end
end
