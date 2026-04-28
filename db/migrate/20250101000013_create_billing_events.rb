# frozen_string_literal: true

class CreateBillingEvents < ActiveRecord::Migration[8.0]
def change
create_table :billing_events, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :event_type, null: false
t.string :stripe_event_id
t.jsonb :payload, default: {}, null: false
t.datetime :processed_at

  t.datetime :created_at, null: false  
end

add_index :billing_events, :stripe_event_id, unique: true, where: "stripe_event_id IS NOT NULL"  
add_index :billing_events, [:workspace_id, :event_type]  
end
end

