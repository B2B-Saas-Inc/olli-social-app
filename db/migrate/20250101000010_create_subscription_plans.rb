# frozen_string_literal: true

class CreateSubscriptionPlans < ActiveRecord::Migration[8.0]
def change
create_table :subscription_plans, id: :uuid do |t|
t.string :name, null: false
t.citext :slug, null: false
t.string :stripe_price_id
t.string :stripe_product_id
t.integer :price_per_user_cents, default: 0, null: false
t.jsonb :features, default: [], null: false
t.jsonb :limits, default: {}, null: false
t.boolean :active, default: true, null: false

  t.timestamps null: false  
end

add_index :subscription_plans, :slug, unique: true  
add_index :subscription_plans, :active  
end
end

