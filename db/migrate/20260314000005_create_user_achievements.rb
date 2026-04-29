# frozen_string_literal: true

class CreateUserAchievements < ActiveRecord::Migration[8.0]
  def change
    unless table_exists?(:user_achievements)
      create_table :user_achievements, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :user, null: false, foreign_key: true, type: :uuid, index: true
        t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
        t.string :achievement_type, null: false
        t.datetime :earned_at, null: false
        t.jsonb :metadata, null: false, default: {}

        t.timestamps
      end
    end

    unless index_exists?(:user_achievements, [:user_id, :workspace_id, :achievement_type], name: "idx_user_achievements_unique")
      add_index :user_achievements, [:user_id, :workspace_id, :achievement_type],
                unique: true,
                name: "idx_user_achievements_unique"
    end
  end
end
