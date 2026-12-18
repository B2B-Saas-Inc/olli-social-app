class AddAgentSettingsToWorkspaceMemberships < ActiveRecord::Migration[8.1]
  def change
    return if column_exists?(:workspace_memberships, :agent_settings)

    add_column :workspace_memberships, :agent_settings, :jsonb, default: {}, null: false
  end
end
