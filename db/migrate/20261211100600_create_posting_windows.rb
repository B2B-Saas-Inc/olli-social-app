# frozen_string_literal: true

# Posting windows (spec 11.6): when posts may go out, one set per workspace.
# Guarded, because production's schema can differ from db/schema.rb.
class CreatePostingWindows < ActiveRecord::Migration[8.1]
  def up
    return if table_exists?(:posting_windows)

    create_table :posting_windows, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: true, index: false
      t.string :name, null: false
      # Wall-clock minutes after midnight in the workspace's time zone.
      t.integer :start_minute, null: false
      t.integer :end_minute, null: false
      # 0 = Monday ... 6 = Sunday.
      t.integer :days, array: true, null: false, default: []
      t.string :timing_mode, null: false, default: "fixed_times"
      t.integer :fixed_times, array: true, null: false, default: []
      t.integer :max_posts
      t.integer :min_gap_minutes
      t.string :platforms, array: true, null: false, default: []
      # Null means everyone.
      t.references :team, type: :uuid, foreign_key: { on_delete: :nullify }, index: false
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    add_index :posting_windows, %i[workspace_id position]
  end

  def down
    drop_table :posting_windows, if_exists: true
  end
end
