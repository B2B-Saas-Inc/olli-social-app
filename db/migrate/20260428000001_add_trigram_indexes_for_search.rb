# frozen_string_literal: true

# Enable the pg_trgm extension and add GIN trigram indexes on all
# searchable text columns. These indexes accelerate ILIKE queries with
# leading-wildcard patterns (e.g. WHERE name ILIKE '%query%') that
# would otherwise require sequential scans.
#
# Addresses LOW-3 from the adversarial audit.
class AddTrigramIndexesForSearch < ActiveRecord::Migration[8.0]
  def up
    # Enable the pg_trgm extension (idempotent -- safe to call repeatedly).
    enable_extension "pg_trgm" unless extension_enabled?("pg_trgm")

    # Users -- searched by email and display name in admin panels and
    # workspace member lookups.
    add_index :users, :email, using: :gin, opclass: :gin_trgm_ops,
              name: "index_users_on_email_trgm"
    add_index :users, :display_name, using: :gin, opclass: :gin_trgm_ops,
              name: "index_users_on_display_name_trgm"

    # Workspaces -- searched by name in admin and workspace switcher.
    add_index :workspaces, :name, using: :gin, opclass: :gin_trgm_ops,
              name: "index_workspaces_on_name_trgm"

    # Campaigns -- searched by title within workspace dashboards.
    add_index :campaigns, :title, using: :gin, opclass: :gin_trgm_ops,
              name: "index_campaigns_on_title_trgm"

    # Drafts -- searched by content when browsing or filtering drafts.
    add_index :drafts, :content, using: :gin, opclass: :gin_trgm_ops,
              name: "index_drafts_on_content_trgm"
  end

  def down
    remove_index :drafts, name: "index_drafts_on_content_trgm"
    remove_index :campaigns, name: "index_campaigns_on_title_trgm"
    remove_index :workspaces, name: "index_workspaces_on_name_trgm"
    remove_index :users, name: "index_users_on_display_name_trgm"
    remove_index :users, name: "index_users_on_email_trgm"

    disable_extension "pg_trgm"
  end
end
