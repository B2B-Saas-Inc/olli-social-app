# frozen_string_literal: true

# The people and companies a workspace has tagged in posts, with who they are on
# each network. A post's text names them by id, so each network can be sent the
# tag it understands when the post is published.
class CreateMentionProfiles < ActiveRecord::Migration[8.1]
  def change
    create_table :mention_profiles, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: true, index: false
      t.references :created_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.string :source_key, null: false
      t.string :name, null: false
      t.string :kind, null: false, default: "person"
      t.string :avatar_url
      t.string :linkedin_urn
      t.string :linkedin_name
      t.string :twitter_handle
      t.string :bluesky_handle
      t.string :bluesky_did
      t.string :threads_username
      t.string :instagram_username
      t.datetime :last_used_at
      t.timestamps
    end

    add_index :mention_profiles, %i[workspace_id source_key], unique: true
    add_index :mention_profiles, %i[workspace_id last_used_at]
  end
end
