# frozen_string_literal: true

# The workspace's shared context for its agents: brand voice, each author's
# voice card, standing rules, facts, products, audiences and insights, each
# with where it came from. A changed entry is a new row that supersedes the
# old one, and context_entry_events keeps the history. Guarded, because
# production's schema can differ from db/schema.rb.
class CreateContextEntries < ActiveRecord::Migration[8.1]
  def up
    unless table_exists?(:context_entries)
      create_table :context_entries, id: :uuid do |t|
        t.uuid :workspace_id, null: false
        t.uuid :author_id
        t.string :kind, null: false
        t.string :title
        t.text :body, null: false
        t.string :status, null: false, default: "active"
        t.string :source_type, null: false
        t.string :source_ref
        t.decimal :confidence, precision: 4, scale: 3
        t.string :created_by_agent
        t.uuid :created_by_id
        t.uuid :agent_run_id
        t.uuid :approved_by_id
        t.datetime :approved_at
        t.datetime :expires_at
        t.uuid :supersedes_id
        t.datetime :retired_at
        t.string :retired_reason
        t.string :fingerprint, null: false
        t.timestamps
      end
      add_index :context_entries, %i[workspace_id status kind]
      add_index :context_entries, %i[workspace_id source_type source_ref], name: "index_context_entries_on_source"
      add_index :context_entries, %i[workspace_id fingerprint]
      add_index :context_entries, :author_id
      add_index :context_entries, :created_by_id
      add_index :context_entries, :approved_by_id
      add_index :context_entries, :agent_run_id
      add_index :context_entries, :supersedes_id
      add_foreign_key :context_entries, :workspaces
      add_foreign_key :context_entries, :users, column: :author_id
      add_foreign_key :context_entries, :users, column: :created_by_id
      add_foreign_key :context_entries, :users, column: :approved_by_id
      add_foreign_key :context_entries, :agent_runs, on_delete: :nullify
      add_foreign_key :context_entries, :context_entries, column: :supersedes_id, on_delete: :nullify
    end

    return if table_exists?(:context_entry_events)

    create_table :context_entry_events, id: :uuid do |t|
      t.uuid :context_entry_id, null: false
      t.uuid :workspace_id, null: false
      t.string :action, null: false
      t.string :actor_type, null: false
      t.string :actor_id
      t.uuid :agent_run_id
      t.text :note
      t.datetime :created_at, null: false
    end
    add_index :context_entry_events, :context_entry_id
    add_index :context_entry_events, %i[workspace_id created_at]
    add_index :context_entry_events, :agent_run_id
    add_foreign_key :context_entry_events, :context_entries, on_delete: :cascade
    add_foreign_key :context_entry_events, :workspaces
    add_foreign_key :context_entry_events, :agent_runs, on_delete: :nullify
  end

  def down
    drop_table :context_entry_events, if_exists: true
    drop_table :context_entries, if_exists: true
  end
end
