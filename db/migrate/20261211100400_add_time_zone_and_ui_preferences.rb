# frozen_string_literal: true

# Workspace time zone (posting windows, goal weeks and streaks follow it) and
# per-person interface preferences, kept on the membership so they can differ
# per workspace. Guarded: production's schema can differ from db/schema.rb.
class AddTimeZoneAndUiPreferences < ActiveRecord::Migration[8.1]
  def up
    add_column :workspaces, :time_zone, :string, null: false, default: "UTC" unless column_exists?(:workspaces, :time_zone)
    return if column_exists?(:workspace_memberships, :ui_preferences)

    add_column :workspace_memberships, :ui_preferences, :jsonb, null: false, default: {}
  end

  def down
    remove_column :workspace_memberships, :ui_preferences if column_exists?(:workspace_memberships, :ui_preferences)
    remove_column :workspaces, :time_zone if column_exists?(:workspaces, :time_zone)
  end
end
