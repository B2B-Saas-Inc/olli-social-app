class AddArchivedAtToSubscriptionPlans < ActiveRecord::Migration[8.0]
  def change
    unless column_exists?(:subscription_plans, :archived_at)
      add_column :subscription_plans, :archived_at, :datetime
    end
  end
end
