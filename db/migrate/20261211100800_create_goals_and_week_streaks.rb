# frozen_string_literal: true

# Goals and weekly streaks (spec 9, 11.10, 11.11). Goals are personal; their
# progress is worked out when read. The week columns sit beside the existing
# day-based ones, whose meaning stays as it is. Guarded, because production's
# schema can differ from db/schema.rb.
class CreateGoalsAndWeekStreaks < ActiveRecord::Migration[8.1]
  def up
    create_goals unless table_exists?(:goals)
    add_column :user_streaks, :current_weeks, :integer, null: false, default: 0 unless column_exists?(:user_streaks, :current_weeks)
    add_column :user_streaks, :longest_weeks, :integer, null: false, default: 0 unless column_exists?(:user_streaks, :longest_weeks)
    add_column :user_streaks, :last_active_week, :date unless column_exists?(:user_streaks, :last_active_week)
  end

  def down
    remove_column :user_streaks, :last_active_week, if_exists: true
    remove_column :user_streaks, :longest_weeks, if_exists: true
    remove_column :user_streaks, :current_weeks, if_exists: true
    drop_table :goals, if_exists: true
  end

  private

  def create_goals
    create_table :goals, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :kind, null: false
      t.integer :target, null: false
      t.string :period, null: false
      t.datetime :archived_at
      t.timestamps
    end
    add_index :goals, %i[workspace_id user_id], where: "archived_at IS NULL", name: "index_goals_active_per_person"
  end
end
