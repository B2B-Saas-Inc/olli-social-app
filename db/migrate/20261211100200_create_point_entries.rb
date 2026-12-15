# frozen_string_literal: true

# The points ledger: one row per thing a member earned points for. The key makes
# each one count once. user_point_balances.total_earned is the sum of a member's
# rows. points_started_at is when a workspace's ledger began, so nothing done
# before it is credited unless someone asks for a backfill.
class CreatePointEntries < ActiveRecord::Migration[8.1]
  def up
    unless table_exists?(:point_entries)
      create_table :point_entries, id: :uuid do |t|
        t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
        t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
        t.string :kind, null: false
        t.integer :points, null: false
        t.integer :quantity, null: false, default: 1
        t.string :key, null: false
        t.string :source_type
        t.uuid :source_id
        t.datetime :occurred_at, null: false
        t.datetime :created_at, null: false
      end
      add_index :point_entries, %i[workspace_id key], unique: true
      add_index :point_entries, %i[workspace_id occurred_at]
      add_index :point_entries, %i[source_type source_id]
    end

    return if column_exists?(:workspaces, :points_started_at)

    add_column :workspaces, :points_started_at, :datetime, null: false, default: -> { "timezone('utc', now())" }
  end

  def down
    remove_column :workspaces, :points_started_at if column_exists?(:workspaces, :points_started_at)
    drop_table :point_entries if table_exists?(:point_entries)
  end
end
