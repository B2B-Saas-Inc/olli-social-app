# One person's Figma sign-in in a workspace, used to bring frames into Studio.
# Kept apart from integrations: it is not a social account or a place to post.
class CreateFigmaConnections < ActiveRecord::Migration[8.1]
  def change
    return if table_exists?(:figma_connections)

    create_table :figma_connections, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :encrypted_access_token
      t.string :encrypted_access_token_iv
      t.string :encrypted_refresh_token
      t.string :encrypted_refresh_token_iv
      t.datetime :token_expires_at
      t.string :figma_user_id
      t.string :handle
      t.timestamps
    end
    add_index :figma_connections, %i[workspace_id user_id], unique: true
  end
end
