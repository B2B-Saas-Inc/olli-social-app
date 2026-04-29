class AddBillingTypeToWorkspaceSubscriptions < ActiveRecord::Migration[8.0]
  def change
    unless column_exists?(:workspace_subscriptions, :billing_type)
      add_column :workspace_subscriptions, :billing_type, :string, default: 'stripe', null: false
    end
    unless index_exists?(:workspace_subscriptions, :billing_type)
      add_index :workspace_subscriptions, :billing_type
    end
  end
end
