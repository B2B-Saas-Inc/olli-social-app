# frozen_string_literal: true

# Add missing database indexes on foreign key and lookup columns.
#
# Audit of db/schema.rb revealed several foreign key columns and
# frequently-queried columns lacking database indexes. Without indexes,
# JOINs and WHERE lookups on these columns require full table scans,
# which degrades performance as the dataset grows.
#
# See MEDIUM-7 in the remediation task for context.
class AddMissingForeignKeyIndexes < ActiveRecord::Migration[8.0]
  # Use disable_ddl_transaction! so each index is added independently.
  # If one index already exists, the migration continues with the rest.
  disable_ddl_transaction!

  def change
    # ── drafts ──
    # drafts.campaign_id is used in WHERE clauses when filtering drafts by campaign.
    add_index :drafts, :campaign_id, algorithm: :concurrently, if_not_exists: true

    # drafts.integration_id is used when looking up which integration published a draft.
    add_index :drafts, :integration_id, algorithm: :concurrently, if_not_exists: true

    # drafts.user_id is a FK used in JOINs for author lookups.
    add_index :drafts, :user_id, algorithm: :concurrently, if_not_exists: true

    # ── campaigns ──
    # campaigns.created_by_id is a FK to users; used in JOINs and WHERE clauses.
    add_index :campaigns, :created_by_id, algorithm: :concurrently, if_not_exists: true

    # ── calendar_events ──
    # calendar_events.workspace_id + platform + status is a common compound query.
    # Individual workspace_id and campaign_id indexes exist; add platform for coverage.
    add_index :calendar_events, :platform, algorithm: :concurrently, if_not_exists: true

    # ── icps ──
    # icps.workspace_id is a FK used in all ICP queries.
    add_index :icps, :workspace_id, algorithm: :concurrently, if_not_exists: true

    # icps.created_by_id is a FK to users.
    add_index :icps, :created_by_id, algorithm: :concurrently, if_not_exists: true

    # ── industries ──
    # industries.workspace_id is a FK used in all industry queries.
    add_index :industries, :workspace_id, algorithm: :concurrently, if_not_exists: true

    # industries.created_by_id is a FK to users.
    add_index :industries, :created_by_id, algorithm: :concurrently, if_not_exists: true

    # ── products ──
    # products.workspace_id is a FK.
    add_index :products, :workspace_id, algorithm: :concurrently, if_not_exists: true

    # products.created_by_id is a FK to users.
    add_index :products, :created_by_id, algorithm: :concurrently, if_not_exists: true

    # ── integrations ──
    # integrations.user_id is a FK used in JOINs.
    add_index :integrations, :user_id, algorithm: :concurrently, if_not_exists: true

    # integrations.workspace_id + platform + status is a common compound lookup.
    add_index :integrations, [:workspace_id, :platform, :status],
              name: "index_integrations_on_ws_platform_status",
              algorithm: :concurrently, if_not_exists: true

    # ── notifications ──
    # notifications.user_id + workspace_id is used for per-user notification queries.
    add_index :notifications, [:user_id, :workspace_id],
              name: "index_notifications_on_user_and_workspace",
              algorithm: :concurrently, if_not_exists: true

    # ── extension_analytics_snapshots ──
    # Commonly queried by workspace_id + snapshot_type + collected_at.
    add_index :extension_analytics_snapshots, [:workspace_id, :snapshot_type],
              name: "index_ext_snapshots_on_ws_and_type",
              algorithm: :concurrently, if_not_exists: true

    # ── onboarding_states ──
    # onboarding_states.workspace_id is a FK.
    add_index :onboarding_states, :workspace_id, algorithm: :concurrently, if_not_exists: true

    # ── checklist_items ──
    # checklist_items.workspace_id is a FK.
    add_index :checklist_items, :workspace_id, algorithm: :concurrently, if_not_exists: true

    # ── oauth_tokens ──
    # oauth_tokens.user_id is a FK used in JOINs.
    add_index :oauth_tokens, :user_id, algorithm: :concurrently, if_not_exists: true

    # oauth_tokens provider + uid is used for OAuth callback lookups.
    add_index :oauth_tokens, [:provider, :uid],
              name: "index_oauth_tokens_on_provider_and_uid",
              algorithm: :concurrently, if_not_exists: true

    # ── extension_tokens ──
    # extension_tokens.user_id is a FK.
    add_index :extension_tokens, :user_id, algorithm: :concurrently, if_not_exists: true

    # extension_tokens.workspace_id is a FK.
    add_index :extension_tokens, :workspace_id, algorithm: :concurrently, if_not_exists: true

    # ── referrals ──
    # referrals.referrer_id and referred_user_id are FKs.
    add_index :referrals, :referrer_id, algorithm: :concurrently, if_not_exists: true
    add_index :referrals, :referred_user_id, algorithm: :concurrently, if_not_exists: true

    # ── rss_feed_items ──
    # rss_feed_items.rss_feed_id is a FK.
    add_index :rss_feed_items, :rss_feed_id, algorithm: :concurrently, if_not_exists: true

    # ── rss_feeds ──
    # rss_feeds.creator_id is a FK to users.
    add_index :rss_feeds, :creator_id, algorithm: :concurrently, if_not_exists: true

    # rss_feeds.workspace_id is a FK.
    add_index :rss_feeds, :workspace_id, algorithm: :concurrently, if_not_exists: true

    # ── follower_snapshots ──
    # Commonly queried by workspace_id + platform + snapshot_date.
    add_index :follower_snapshots, [:workspace_id, :platform, :snapshot_date],
              name: "index_follower_snapshots_on_ws_platform_date",
              algorithm: :concurrently, if_not_exists: true

    # ── invoices ──
    # invoices.workspace_id is a FK.
    add_index :invoices, :workspace_id, algorithm: :concurrently, if_not_exists: true

    # ── notification_preferences ──
    # notification_preferences.user_id + workspace_id are FKs.
    add_index :notification_preferences, [:user_id, :workspace_id],
              name: "index_notification_prefs_on_user_and_workspace",
              algorithm: :concurrently, if_not_exists: true

    # ── feature_usages ──
    # feature_usages.workspace_id is a FK.
    add_index :feature_usages, :workspace_id, algorithm: :concurrently, if_not_exists: true

    # ── pixel_configs ──
    # pixel_configs.workspace_id is a FK.
    add_index :pixel_configs, :workspace_id, algorithm: :concurrently, if_not_exists: true

    # pixel_configs.pixel_id is used in WHERE lookups from the pixel controller.
    add_index :pixel_configs, :pixel_id, algorithm: :concurrently, if_not_exists: true

    # ── page_views ──
    # page_views.workspace_id is a FK.
    add_index :page_views, :workspace_id, algorithm: :concurrently, if_not_exists: true
  end
end
