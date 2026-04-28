# frozen_string_literal: true

class CreateWorkspaceSubscriptions < ActiveRecord::Migration[8.0]
def change
create_table :workspace_subscriptions, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid, index: false
t.references :subscription_plan, null: false, foreign_key: true, type: :uuid
t.string :stripe_customer_id
t.string :stripe_subscription_id
t.integer :status, null: false, default: 0 # enum: active, past_due, canceled, trialing, incomplete
t.datetime :trial_ends_at
t.datetime :current_period_start
t.datetime :current_period_end
t.boolean :cancel_at_period_end, default: false, null: false
t.integer :user_count, default: 0, null: false
t.integer :price_per_user_cents, default: 0, null: false

  t.timestamps null: false  
end

add_index :workspace_subscriptions, :workspace_id, unique: true  
add_index :workspace_subscriptions, :stripe_customer_id, unique: true, where: "stripe_customer_id IS NOT NULL"  
add_index :workspace_subscriptions, :stripe_subscription_id, unique: true, where: "stripe_subscription_id IS NOT NULL"  
add_index :workspace_subscriptions, :status  
end
end

