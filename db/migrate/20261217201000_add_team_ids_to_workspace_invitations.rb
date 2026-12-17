# frozen_string_literal: true

# The teams an invited person joins when they accept, so people can be sorted
# into teams before they have an account.
class AddTeamIdsToWorkspaceInvitations < ActiveRecord::Migration[8.1]
  def change
    add_column :workspace_invitations, :team_ids, :uuid, array: true, null: false, default: [], if_not_exists: true
  end
end
