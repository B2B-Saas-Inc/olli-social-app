# frozen_string_literal: true

# Share links for one post's preview: an unguessable token per post that anyone
# can open without signing in, until its owner revokes it. Guarded, because
# production's schema can differ from db/schema.rb.
class CreatePostPreviewLinks < ActiveRecord::Migration[8.1]
  def up
    unless table_exists?(:post_preview_links)
      create_table :post_preview_links, id: :uuid do |t|
        t.references :calendar_event, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
        t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
        t.string :token, null: false
        t.references :created_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
        t.datetime :revoked_at
        t.datetime :last_viewed_at
        t.timestamps
      end
    end

    add_index :post_preview_links, :token, unique: true unless index_exists?(:post_preview_links, :token)
    # At most one link per post that has not been revoked.
    unless index_exists?(:post_preview_links, :calendar_event_id, name: "index_post_preview_links_one_active_per_event")
      add_index :post_preview_links, :calendar_event_id, unique: true, where: "revoked_at IS NULL",
                                                         name: "index_post_preview_links_one_active_per_event"
    end
    add_index :post_preview_links, :workspace_id unless index_exists?(:post_preview_links, :workspace_id)
  end

  def down
    drop_table :post_preview_links, if_exists: true
  end
end
