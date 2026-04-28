# frozen_string_literal: true

class CreateOnboardingStates < ActiveRecord::Migration[8.0]
def change
create_table :onboarding_states, id: :uuid do |t|
t.references :user, null: false, foreign_key: true, type: :uuid
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.jsonb :steps, default: {}, null: false
t.datetime :completed_at

  t.timestamps null: false  
end

add_index :onboarding_states, [:user_id, :workspace_id], unique: true  
end
end

