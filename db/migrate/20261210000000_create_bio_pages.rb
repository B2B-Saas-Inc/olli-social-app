# frozen_string_literal: true

# Link in bio: a page a workspace puts in its social profiles, the links on it,
# its views and the reports about it. Bio links are short links (bio_item_id),
# so their clicks land in short_link_clicks, which also learns the visitor's
# country, the source that sent them and a daily-salted visitor hash.
# Guarded so that a database that already has any part of this still migrates.
class CreateBioPages < ActiveRecord::Migration[8.1]
  def up
    create_table :bio_pages, id: :uuid, if_not_exists: true do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: true, index: false
      t.references :workspace_membership, type: :uuid, foreign_key: { on_delete: :cascade }
      t.references :short_link_domain, type: :uuid, foreign_key: { on_delete: :nullify }
      t.references :avatar_asset, type: :uuid, foreign_key: { to_table: :assets, on_delete: :nullify }
      t.citext :handle, null: false
      t.string :previous_handle
      t.datetime :handle_changed_at
      t.string :status, null: false, default: "draft"
      t.string :display_name, null: false, default: ""
      t.text :bio, null: false, default: ""
      t.jsonb :theme, null: false, default: {}
      t.jsonb :settings, null: false, default: {}
      t.datetime :published_at
      t.datetime :disabled_at
      t.string :disabled_reason
      t.timestamps
    end
    add_index :bio_pages, :handle, unique: true, if_not_exists: true
    add_index :bio_pages, :previous_handle, if_not_exists: true
    add_index :bio_pages, :workspace_id, if_not_exists: true
    add_index :bio_pages, :workspace_id, unique: true, where: "workspace_membership_id IS NULL",
                                         name: "index_bio_pages_one_per_workspace", if_not_exists: true
    add_index :bio_pages, :short_link_domain_id, unique: true, where: "short_link_domain_id IS NOT NULL",
                                                 name: "index_bio_pages_one_per_domain", if_not_exists: true

    create_table :bio_items, id: :uuid, if_not_exists: true do |t|
      t.references :bio_page, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :workspace, type: :uuid, null: false, foreign_key: true
      t.references :thumbnail_asset, type: :uuid, foreign_key: { to_table: :assets, on_delete: :nullify }
      t.string :kind, null: false, default: "link"
      t.integer :position, null: false, default: 0
      t.string :title, null: false, default: ""
      t.text :url
      t.string :network
      t.boolean :enabled, null: false, default: true
      t.boolean :highlighted, null: false, default: false
      t.datetime :starts_at
      t.datetime :ends_at
      t.string :disabled_reason
      t.timestamps
    end
    add_index :bio_items, %i[bio_page_id position], if_not_exists: true

    create_table :bio_page_views, id: :uuid, if_not_exists: true do |t|
      t.references :bio_page, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :workspace, type: :uuid, null: false, foreign_key: true, index: false
      t.datetime :viewed_at, null: false
      t.string :source, null: false, default: "direct"
      t.string :referrer_host
      t.string :utm_source
      t.string :utm_medium
      t.string :utm_campaign
      t.string :country, limit: 2
      t.string :device, null: false, default: "other"
      t.string :in_app
      t.string :visitor_hash
      t.boolean :bot, null: false, default: false
    end
    add_index :bio_page_views, %i[bio_page_id viewed_at], if_not_exists: true
    add_index :bio_page_views, %i[workspace_id viewed_at], if_not_exists: true

    create_table :bio_page_reports, id: :uuid, if_not_exists: true do |t|
      t.references :bio_page, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :reason, null: false
      t.text :details
      t.datetime :resolved_at
      t.datetime :created_at, null: false
    end

    add_reference :short_links, :bio_item, type: :uuid, foreign_key: { to_table: :bio_items, on_delete: :nullify },
                                           if_not_exists: true
    add_column :short_link_clicks, :country, :string, limit: 2, if_not_exists: true
    add_column :short_link_clicks, :source, :string, if_not_exists: true
    add_column :short_link_clicks, :visitor_hash, :string, if_not_exists: true
  end

  def down
    remove_column :short_link_clicks, :visitor_hash, if_exists: true
    remove_column :short_link_clicks, :source, if_exists: true
    remove_column :short_link_clicks, :country, if_exists: true
    remove_reference :short_links, :bio_item, foreign_key: { to_table: :bio_items }, if_exists: true
    drop_table :bio_page_reports, if_exists: true
    drop_table :bio_page_views, if_exists: true
    drop_table :bio_items, if_exists: true
    drop_table :bio_pages, if_exists: true
  end
end
