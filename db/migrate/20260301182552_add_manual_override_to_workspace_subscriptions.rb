# frozen_string_literal: true

class AddManualOverrideToWorkspaceSubscriptions < ActiveRecord::Migration[8.1]
  def change
    add_column :workspace_subscriptions, :manual_override, :boolean, default: false, null: false
  end
end
