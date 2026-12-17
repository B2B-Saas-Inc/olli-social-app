# frozen_string_literal: true

# One row per agent run: who or what started it, the run that delegated to
# it, its input and output, what it cost and the PostHog trace it belongs to.
# Guarded, because production's schema can differ from db/schema.rb.
class CreateAgentRuns < ActiveRecord::Migration[8.1]
  def up
    return if table_exists?(:agent_runs)

    create_table :agent_runs, id: :uuid do |t|
      t.uuid :workspace_id, null: false
      t.uuid :user_id
      t.uuid :parent_run_id
      t.string :agent, null: false
      t.string :trigger, null: false
      t.string :status, null: false, default: "running"
      t.jsonb :input, null: false, default: {}
      t.jsonb :output, null: false, default: {}
      t.text :error
      t.string :trace_id, null: false
      t.string :span_id, null: false
      t.decimal :cost_usd, precision: 12, scale: 6, null: false, default: 0
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps
    end
    add_index :agent_runs, %i[workspace_id created_at]
    add_index :agent_runs, :parent_run_id
    add_index :agent_runs, %i[agent status]
    add_index :agent_runs, :trace_id
    add_index :agent_runs, :created_at
    add_foreign_key :agent_runs, :workspaces
    add_foreign_key :agent_runs, :users
    add_foreign_key :agent_runs, :agent_runs, column: :parent_run_id
  end

  def down
    drop_table :agent_runs, if_exists: true
  end
end
