class ScopeNewsletterKeys < ActiveRecord::Migration[8.1]
  def change
    add_reference :api_keys, :newsletter_workspace, type: :uuid, foreign_key: { to_table: :workspaces, on_delete: :cascade }
    # Historical identifiers survive revocation and disconnection.
    add_column :drafts, :newsletter_key_id, :uuid
    add_column :drafts, :newsletter_account_id, :uuid
  end
end
