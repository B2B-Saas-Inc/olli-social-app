# frozen_string_literal: true

class CreateUsageQuotas < ActiveRecord::Migration[8.0]
def change
create_table :usage_quotas, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid, index: false
t.references :subscription_plan, null: false, foreign_key: true, type: :uuid
t.jsonb :limits, default: {}, null: false

  t.timestamps null: false  
end

add_index :usage_quotas, :workspace_id, unique: true  
end
end

