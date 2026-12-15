# frozen_string_literal: true

# The Feed (spec 11.2): what the team is cleared to share. Guarded, because
# production's schema can differ from db/schema.rb.
class CreateFeedItems < ActiveRecord::Migration[8.1]
  def up
    return if table_exists?(:feed_items)

    create_table :feed_items, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: true, index: false
      t.string :source_type, null: false
      t.uuid :source_id
      t.string :url, null: false
      t.string :canonical_url, null: false
      t.string :title
      t.text :body_text
      t.string :site_name
      t.text :description
      # Where the picture came from; the copy itself is an attachment.
      t.string :image_source_url
      t.integer :image_width
      t.integer :image_height
      t.text :quote
      t.string :note
      # Further clips of a waiting item: [{ user_id, quote, note, at }].
      t.jsonb :additional_clips, null: false, default: []
      t.string :clip_origin
      t.string :status, null: false, default: "pending"
      t.references :submitted_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.references :approved_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.datetime :approved_at
      t.references :dismissed_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.datetime :dismissed_at
      t.references :pinned_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.datetime :pinned_at
      t.timestamps
    end

    add_index :feed_items, %i[workspace_id status created_at], order: { created_at: :desc }
    add_index :feed_items, %i[workspace_id canonical_url], unique: true, where: "status <> 'dismissed'",
                                                           name: "index_feed_items_on_workspace_and_canonical_url"
    add_index :feed_items, %i[source_type source_id]
    add_index :feed_items, :submitted_by_id
  end

  def down
    drop_table :feed_items, if_exists: true
  end
end
