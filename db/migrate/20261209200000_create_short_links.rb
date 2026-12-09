# frozen_string_literal: true

# Short links made when a post is published, a workspace's own short-link
# domains, and the clicks on those links. Guarded so that a database that
# already has any part of this (see the April merge) still migrates.
class CreateShortLinks < ActiveRecord::Migration[8.1]
  def up
    create_table :short_link_domains, id: :uuid, if_not_exists: true do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: true
      t.citext :hostname, null: false
      t.string :status, null: false, default: "pending_dns"
      t.string :verification_token, null: false
      t.datetime :verified_at
      t.datetime :certificate_issued_at
      t.datetime :last_checked_at
      t.string :last_error
      t.timestamps
    end
    add_index :short_link_domains, :hostname, unique: true, if_not_exists: true
    add_index :short_link_domains, :status, if_not_exists: true

    create_table :short_links, id: :uuid, if_not_exists: true do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: true, index: false
      t.references :calendar_event, type: :uuid, foreign_key: { on_delete: :nullify }
      t.references :short_link_domain, type: :uuid, foreign_key: true
      t.string :host, null: false
      t.string :code, null: false
      t.text :destination_url, null: false
      t.text :target_url, null: false
      t.string :network, null: false
      t.datetime :disabled_at
      t.string :disabled_reason
      t.timestamps
    end
    add_index :short_links, %i[host code], unique: true, if_not_exists: true
    add_index :short_links, %i[workspace_id created_at], if_not_exists: true

    create_table :short_link_clicks, id: :uuid, if_not_exists: true do |t|
      t.references :short_link, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :workspace, type: :uuid, null: false, foreign_key: true, index: false
      t.datetime :clicked_at, null: false
      t.string :network, null: false
      t.string :referrer_host
      t.string :device, null: false, default: "other"
      t.boolean :bot, null: false, default: false
    end
    add_index :short_link_clicks, %i[short_link_id clicked_at], if_not_exists: true
    add_index :short_link_clicks, %i[workspace_id clicked_at], if_not_exists: true

    add_column :drafts, :link_settings, :jsonb, default: {}, null: false, if_not_exists: true
    add_column :calendar_events, :link_settings, :jsonb, default: {}, null: false, if_not_exists: true
  end

  def down
    remove_column :calendar_events, :link_settings, if_exists: true
    remove_column :drafts, :link_settings, if_exists: true
    drop_table :short_link_clicks, if_exists: true
    drop_table :short_links, if_exists: true
    drop_table :short_link_domains, if_exists: true
  end
end
