# frozen_string_literal: true

# Which olli workspace a Slack channel acts in, for a Slack team that several
# workspaces of one organization have connected.
class CreateSlackChannelLinks < ActiveRecord::Migration[8.0]
  def change
    create_table :slack_channel_links, id: :uuid do |t|
      t.string :team_id, null: false
      t.string :channel_id, null: false
      t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps
    end

    add_index :slack_channel_links, %i[team_id channel_id], unique: true
  end
end
