# frozen_string_literal: true

class CreateNotificationPreferences < ActiveRecord::Migration[7.2]
  def change
    create_table :notification_preferences, id: :uuid do |t|
      t.references :user, null: false, foreign_key: true, type: :uuid
      t.references :workspace, null: false, foreign_key: true, type: :uuid
      t.jsonb :preferences, null: false, default: {}

      t.timestamps
    end

    add_index :notification_preferences, [:user_id, :workspace_id], unique: true
  end
end
