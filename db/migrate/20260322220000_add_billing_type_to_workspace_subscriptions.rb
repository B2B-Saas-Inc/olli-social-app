# frozen_string_literal: true

class AddBillingTypeToWorkspaceSubscriptions < ActiveRecord::Migration[8.0]
  def change
    add_column :workspace_subscriptions, :billing_type, :string, default: 'stripe', null: false
    add_index :workspace_subscriptions, :billing_type
  end
end
