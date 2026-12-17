# frozen_string_literal: true

# Who writes an automation's post: the campaign's prompts ("campaign"), or
# the platform writer agent ("agents"), whose posts always wait for approval.
class AddWriterToAutomations < ActiveRecord::Migration[8.1]
  def change
    return if column_exists?(:automations, :writer)

    add_column :automations, :writer, :string, default: "campaign", null: false
  end
end
