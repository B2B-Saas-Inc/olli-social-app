# frozen_string_literal: true

# The time the scheduling agent suggests for a draft, with its reason. Only a
# suggestion: nothing is scheduled from it.
class AddScheduleSuggestionToDrafts < ActiveRecord::Migration[8.1]
  def change
    return if column_exists?(:drafts, :schedule_suggestion)

    add_column :drafts, :schedule_suggestion, :jsonb, default: {}, null: false
  end
end
