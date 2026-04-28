# frozen_string_literal: true

class AddArchivedAtToSubscriptionPlans < ActiveRecord::Migration[8.0]
  def change
    add_column :subscription_plans, :archived_at, :datetime
  end
end
