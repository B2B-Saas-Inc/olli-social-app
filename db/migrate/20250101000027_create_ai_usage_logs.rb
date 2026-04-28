# frozen_string_literal: true

class CreateAIUsageLogs < ActiveRecord::Migration[8.0]
def change
create_table :ai_usage_logs, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.references :user, null: false, foreign_key: true, type: :uuid
t.string :model_name, null: false
t.integer :input_tokens, default: 0, null: false
t.integer :output_tokens, default: 0, null: false
t.integer :cost_cents, default: 0, null: false
t.string :feature, null: false

  t.datetime :created_at, null: false  
end

add_index :ai_usage_logs, [:workspace_id, :created_at]  
add_index :ai_usage_logs, [:workspace_id, :feature]  
end
end

