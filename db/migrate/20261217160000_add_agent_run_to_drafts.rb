# frozen_string_literal: true

# The writer run that wrote a draft, so its candidates, scores and checks can
# be read back. Guarded, because production's schema can differ from
# db/schema.rb.
class AddAgentRunToDrafts < ActiveRecord::Migration[8.1]
  def up
    return if column_exists?(:drafts, :agent_run_id)

    add_column :drafts, :agent_run_id, :uuid
    add_index :drafts, :agent_run_id
    add_foreign_key :drafts, :agent_runs, on_delete: :nullify
  end

  def down
    remove_column :drafts, :agent_run_id, if_exists: true
  end
end
