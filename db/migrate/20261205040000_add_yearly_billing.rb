# frozen_string_literal: true

# A plan can carry a yearly Stripe price beside its monthly one, and a
# subscription records which of the two it bills on.
class AddYearlyBilling < ActiveRecord::Migration[8.1]
  def change
    add_column :subscription_plans, :annual_stripe_price_id, :string, if_not_exists: true
    add_column :subscription_plans, :annual_price_cents, :integer, if_not_exists: true
    add_column :workspace_subscriptions, :billing_interval, :string, if_not_exists: true
  end
end
