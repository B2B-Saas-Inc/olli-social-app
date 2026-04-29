# frozen_string_literal: true

class CreateUserStreaks < ActiveRecord::Migration[8.0]
  def change
    unless table_exists?(:user_streaks)
      create_table :user_streaks, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :user, null: false, foreign_key: true, type: :uuid, index: true
        t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
        t.integer :current_streak, null: false, default: 0
        t.integer :longest_streak, null: false, default: 0
        t.date :last_active_date
        t.date :streak_start_date

        t.timestamps
      end
    end

    unless index_exists?(:user_streaks, [:user_id, :workspace_id])
      add_index :user_streaks, [:user_id, :workspace_id], unique: true
    end
  end
end
