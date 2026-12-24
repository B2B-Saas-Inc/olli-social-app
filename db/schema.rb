# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_23_190000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "citext"
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pgcrypto"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "admin_audit_logs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "action", null: false
    t.uuid "admin_id", null: false
    t.datetime "created_at", null: false
    t.jsonb "metadata", default: {}
    t.string "resource_id"
    t.string "resource_type", null: false
    t.datetime "updated_at", null: false
    t.index ["action"], name: "index_admin_audit_logs_on_action"
    t.index ["admin_id"], name: "index_admin_audit_logs_on_admin_id"
    t.index ["created_at"], name: "index_admin_audit_logs_on_created_at"
    t.index ["resource_type", "resource_id"], name: "index_admin_audit_logs_on_resource_type_and_resource_id"
  end

  create_table "agent_oauth_clients", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "client_uri"
    t.datetime "created_at", null: false
    t.string "logo_uri"
    t.string "name", null: false
    t.text "redirect_uris", default: [], null: false, array: true
    t.datetime "updated_at", null: false
  end

  create_table "agent_oauth_codes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "agent_oauth_client_id", null: false
    t.string "code_challenge", null: false
    t.string "code_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "redirect_uri", null: false
    t.string "resource"
    t.datetime "updated_at", null: false
    t.datetime "used_at"
    t.uuid "user_id", null: false
    t.index ["agent_oauth_client_id"], name: "index_agent_oauth_codes_on_agent_oauth_client_id"
    t.index ["code_digest"], name: "index_agent_oauth_codes_on_code_digest", unique: true
    t.index ["user_id"], name: "index_agent_oauth_codes_on_user_id"
  end

  create_table "agent_oauth_tokens", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "access_token_digest", null: false
    t.uuid "agent_oauth_client_id", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.uuid "grant_id", null: false
    t.datetime "last_used_at"
    t.datetime "refresh_expires_at", null: false
    t.string "refresh_token_digest", null: false
    t.string "resource"
    t.datetime "revoked_at"
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["access_token_digest"], name: "index_agent_oauth_tokens_on_access_token_digest", unique: true
    t.index ["agent_oauth_client_id"], name: "index_agent_oauth_tokens_on_agent_oauth_client_id"
    t.index ["grant_id"], name: "index_agent_oauth_tokens_on_grant_id"
    t.index ["refresh_token_digest"], name: "index_agent_oauth_tokens_on_refresh_token_digest", unique: true
    t.index ["user_id", "revoked_at"], name: "index_agent_oauth_tokens_on_user_id_and_revoked_at"
  end

  create_table "agent_runs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "agent", null: false
    t.decimal "cost_usd", precision: 12, scale: 6, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.text "error"
    t.datetime "finished_at"
    t.jsonb "input", default: {}, null: false
    t.integer "input_tokens", default: 0, null: false
    t.jsonb "output", default: {}, null: false
    t.integer "output_tokens", default: 0, null: false
    t.uuid "parent_run_id"
    t.string "span_id", null: false
    t.datetime "started_at"
    t.string "status", default: "running", null: false
    t.string "trace_id", null: false
    t.string "trigger", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id"
    t.uuid "workspace_id", null: false
    t.index ["agent", "status"], name: "index_agent_runs_on_agent_and_status"
    t.index ["created_at"], name: "index_agent_runs_on_created_at"
    t.index ["parent_run_id"], name: "index_agent_runs_on_parent_run_id"
    t.index ["trace_id"], name: "index_agent_runs_on_trace_id"
    t.index ["workspace_id", "created_at"], name: "index_agent_runs_on_workspace_id_and_created_at"
  end

  create_table "ai_conversations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "metadata", default: {}
    t.string "status", default: "active"
    t.string "title"
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["status"], name: "index_ai_conversations_on_status"
    t.index ["user_id"], name: "index_ai_conversations_on_user_id"
    t.index ["workspace_id", "user_id"], name: "index_ai_conversations_on_workspace_id_and_user_id"
    t.index ["workspace_id"], name: "index_ai_conversations_on_workspace_id"
  end

  create_table "ai_messages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "ai_conversation_id", null: false
    t.string "client_turn_id"
    t.text "content"
    t.datetime "created_at", null: false
    t.integer "input_tokens"
    t.integer "output_tokens"
    t.string "role", null: false
    t.jsonb "tool_input"
    t.string "tool_name"
    t.jsonb "tool_result"
    t.datetime "updated_at", null: false
    t.index ["ai_conversation_id", "client_turn_id"], name: "index_ai_messages_on_ai_conversation_id_and_client_turn_id", unique: true, where: "(client_turn_id IS NOT NULL)"
    t.index ["ai_conversation_id"], name: "index_ai_messages_on_ai_conversation_id"
    t.index ["role"], name: "index_ai_messages_on_role"
  end

  create_table "ai_usage_logs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "cost_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.string "feature", null: false
    t.integer "input_tokens", default: 0, null: false
    t.string "model_name", null: false
    t.integer "output_tokens", default: 0, null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["user_id"], name: "index_ai_usage_logs_on_user_id"
    t.index ["workspace_id", "created_at"], name: "index_ai_usage_logs_on_workspace_id_and_created_at"
    t.index ["workspace_id", "feature"], name: "index_ai_usage_logs_on_workspace_id_and_feature"
    t.index ["workspace_id"], name: "index_ai_usage_logs_on_workspace_id"
  end

  create_table "amplification_actions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "amplification_post_id", null: false
    t.uuid "user_id", null: false
    t.uuid "social_account_id"
    t.string "platform", null: false
    t.string "kind", null: false
    t.string "target_post_id"
    t.text "body"
    t.string "status", default: "pending", null: false
    t.string "proof_id"
    t.string "error_message"
    t.string "source", default: "web", null: false
    t.datetime "verified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["amplification_post_id", "user_id", "platform", "kind"], name: "idx_amplification_actions_once", unique: true
    t.index ["social_account_id"], name: "index_amplification_actions_on_social_account_id"
    t.index ["status", "updated_at"], name: "index_amplification_actions_on_status_and_updated_at"
    t.index ["user_id"], name: "index_amplification_actions_on_user_id"
    t.index ["workspace_id"], name: "index_amplification_actions_on_workspace_id"
  end

  create_table "amplification_participants", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "amplification_post_id", null: false
    t.datetime "created_at", null: false
    t.uuid "user_id", null: false
    t.index ["amplification_post_id", "user_id"], name: "idx_amp_participants_unique", unique: true
    t.index ["amplification_post_id"], name: "index_amplification_participants_on_amplification_post_id"
    t.index ["user_id"], name: "index_amplification_participants_on_user_id"
  end

  create_table "amplification_posts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "content_preview"
    t.datetime "created_at", null: false
    t.jsonb "metrics", default: {}, null: false
    t.string "original_post_id", null: false
    t.string "platform", null: false
    t.string "post_url"
    t.uuid "submitted_by_id"
    t.string "target_audience"
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.jsonb "live_links", default: [], null: false
    t.text "suggested_comment"
    t.index ["original_post_id"], name: "index_amplification_posts_on_original_post_id"
    t.index ["submitted_by_id"], name: "index_amplification_posts_on_submitted_by_id"
    t.index ["workspace_id", "platform"], name: "index_amplification_posts_on_workspace_id_and_platform"
    t.index ["workspace_id"], name: "index_amplification_posts_on_workspace_id"
  end

  create_table "api_keys", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_used_at"
    t.string "name", null: false
    t.string "token_digest", null: false
    t.string "token_prefix", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "newsletter_workspace_id"
    t.index ["newsletter_workspace_id"], name: "index_api_keys_on_newsletter_workspace_id"
    t.index ["token_prefix"], name: "index_api_keys_on_token_prefix"
    t.index ["user_id", "token_prefix"], name: "index_api_keys_on_user_id_and_token_prefix"
    t.index ["user_id"], name: "index_api_keys_on_user_id"
  end

  create_table "assets", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "asset_type", default: 0, null: false
    t.datetime "created_at", null: false
    t.string "file_format"
    t.bigint "file_size_bytes"
    t.string "name", null: false
    t.string "source_url"
    t.text "tags", default: [], array: true
    t.string "thumbnail_url"
    t.datetime "updated_at", null: false
    t.uuid "uploaded_by_id"
    t.string "url"
    t.uuid "workspace_id", null: false
    t.uuid "rendition_of_id"
    t.string "thumbnail_kind"
    t.string "preview_status"
    t.datetime "preview_checked_at"
    t.index ["rendition_of_id"], name: "index_assets_on_rendition_of_id"
    t.index ["tags"], name: "index_assets_on_tags", using: :gin
    t.index ["uploaded_by_id"], name: "index_assets_on_uploaded_by_id"
    t.index ["workspace_id", "asset_type"], name: "index_assets_on_workspace_id_and_asset_type"
    t.index ["workspace_id"], name: "index_assets_on_workspace_id"
  end

  create_table "automation_runs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "automation_id", null: false
    t.uuid "workspace_id", null: false
    t.boolean "test", default: false, null: false
    t.string "status", default: "running", null: false
    t.uuid "rss_feed_item_id"
    t.uuid "feed_item_id"
    t.jsonb "payload", default: {}, null: false
    t.string "idempotency_key"
    t.uuid "studio_render_id"
    t.uuid "draft_id"
    t.uuid "calendar_event_ids", default: [], null: false, array: true
    t.datetime "scheduled_for"
    t.integer "failed_step"
    t.text "error"
    t.string "title"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["automation_id", "created_at"], name: "index_automation_runs_on_automation_id_and_created_at"
    t.index ["automation_id", "idempotency_key"], name: "index_automation_runs_on_automation_id_and_idempotency_key", where: "(idempotency_key IS NOT NULL)"
    t.index ["automation_id", "rss_feed_item_id"], name: "index_automation_runs_one_per_item", unique: true, where: "((rss_feed_item_id IS NOT NULL) AND (test = false))"
    t.index ["feed_item_id"], name: "index_automation_runs_on_feed_item_id"
    t.index ["workspace_id"], name: "index_automation_runs_on_workspace_id"
  end

  create_table "automations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "created_by_id"
    t.string "name", null: false
    t.boolean "enabled", default: false, null: false
    t.string "trigger_type", null: false
    t.uuid "rss_feed_id"
    t.string "webhook_token"
    t.text "encrypted_webhook_secret"
    t.string "encrypted_webhook_secret_iv"
    t.jsonb "field_map", default: {}, null: false
    t.uuid "studio_template_id"
    t.uuid "campaign_id"
    t.string "prompt_mode", default: "rotate", null: false
    t.integer "prompt_cursor", default: 0, null: false
    t.uuid "social_account_ids", default: [], null: false, array: true
    t.string "schedule_mode", default: "next_open_slot", null: false
    t.boolean "hold_for_approval", default: false, null: false
    t.integer "consecutive_failures", default: 0, null: false
    t.datetime "enabled_at"
    t.datetime "last_run_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "writer", default: "campaign", null: false
    t.index ["rss_feed_id"], name: "index_automations_on_rss_feed_id"
    t.index ["webhook_token"], name: "index_automations_on_webhook_token", unique: true, where: "(webhook_token IS NOT NULL)"
    t.index ["workspace_id"], name: "index_automations_on_workspace_id"
  end

  create_table "billing_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "event_type", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "processed_at"
    t.string "stripe_event_id"
    t.uuid "workspace_id", null: false
    t.index ["stripe_event_id"], name: "index_billing_events_on_stripe_event_id", unique: true, where: "(stripe_event_id IS NOT NULL)"
    t.index ["workspace_id", "event_type"], name: "index_billing_events_on_workspace_id_and_event_type"
    t.index ["workspace_id"], name: "index_billing_events_on_workspace_id"
  end

  create_table "bio_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "bio_page_id", null: false
    t.uuid "workspace_id", null: false
    t.uuid "thumbnail_asset_id"
    t.string "kind", default: "link", null: false
    t.integer "position", default: 0, null: false
    t.string "title", default: "", null: false
    t.text "url"
    t.string "network"
    t.boolean "enabled", default: true, null: false
    t.boolean "highlighted", default: false, null: false
    t.datetime "starts_at"
    t.datetime "ends_at"
    t.string "disabled_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bio_page_id", "position"], name: "index_bio_items_on_bio_page_id_and_position"
    t.index ["thumbnail_asset_id"], name: "index_bio_items_on_thumbnail_asset_id"
    t.index ["workspace_id"], name: "index_bio_items_on_workspace_id"
  end

  create_table "bio_page_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "bio_page_id", null: false
    t.string "reason", null: false
    t.text "details"
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.index ["bio_page_id"], name: "index_bio_page_reports_on_bio_page_id"
  end

  create_table "bio_page_views", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "bio_page_id", null: false
    t.uuid "workspace_id", null: false
    t.datetime "viewed_at", null: false
    t.string "source", default: "direct", null: false
    t.string "referrer_host"
    t.string "utm_source"
    t.string "utm_medium"
    t.string "utm_campaign"
    t.string "country", limit: 2
    t.string "device", default: "other", null: false
    t.string "in_app"
    t.string "visitor_hash"
    t.boolean "bot", default: false, null: false
    t.index ["bio_page_id", "viewed_at"], name: "index_bio_page_views_on_bio_page_id_and_viewed_at"
    t.index ["workspace_id", "viewed_at"], name: "index_bio_page_views_on_workspace_id_and_viewed_at"
  end

  create_table "bio_pages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "workspace_membership_id"
    t.uuid "short_link_domain_id"
    t.uuid "avatar_asset_id"
    t.citext "handle", null: false
    t.string "previous_handle"
    t.datetime "handle_changed_at"
    t.string "status", default: "draft", null: false
    t.string "display_name", default: "", null: false
    t.text "bio", default: "", null: false
    t.jsonb "theme", default: {}, null: false
    t.jsonb "settings", default: {}, null: false
    t.datetime "published_at"
    t.datetime "disabled_at"
    t.string "disabled_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["avatar_asset_id"], name: "index_bio_pages_on_avatar_asset_id"
    t.index ["handle"], name: "index_bio_pages_on_handle", unique: true
    t.index ["previous_handle"], name: "index_bio_pages_on_previous_handle"
    t.index ["short_link_domain_id"], name: "index_bio_pages_on_short_link_domain_id"
    t.index ["short_link_domain_id"], name: "index_bio_pages_one_per_domain", unique: true, where: "(short_link_domain_id IS NOT NULL)"
    t.index ["workspace_id"], name: "index_bio_pages_on_workspace_id"
    t.index ["workspace_id"], name: "index_bio_pages_one_per_workspace", unique: true, where: "(workspace_membership_id IS NULL)"
    t.index ["workspace_membership_id"], name: "index_bio_pages_on_workspace_membership_id"
  end

  create_table "bio_signups", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "bio_page_id", null: false
    t.uuid "workspace_id", null: false
    t.string "name", null: false
    t.citext "email", null: false
    t.string "webhook_status"
    t.integer "webhook_attempts", default: 0, null: false
    t.datetime "webhook_delivered_at"
    t.string "webhook_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bio_page_id", "created_at"], name: "index_bio_signups_on_bio_page_id_and_created_at"
    t.index ["bio_page_id", "email"], name: "index_bio_signups_on_bio_page_id_and_email", unique: true
    t.index ["workspace_id"], name: "index_bio_signups_on_workspace_id"
  end

  create_table "brand_fonts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "category", default: "sans-serif", null: false
    t.datetime "created_at", null: false
    t.string "family", null: false
    t.string "file_format", null: false
    t.string "style", default: "normal", null: false
    t.datetime "updated_at", null: false
    t.uuid "uploaded_by_id"
    t.integer "weight", default: 400, null: false
    t.uuid "workspace_id", null: false
    t.index ["uploaded_by_id"], name: "index_brand_fonts_on_uploaded_by_id"
    t.index ["workspace_id", "family"], name: "index_brand_fonts_on_workspace_id_and_family"
  end

  create_table "calendar_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "assigned_to_id"
    t.string "author_type"
    t.uuid "campaign_id"
    t.text "content"
    t.datetime "created_at", null: false
    t.uuid "integration_id"
    t.jsonb "link_settings", default: {}, null: false
    t.jsonb "linkedin_metrics", default: {}
    t.string "linkedin_post_id"
    t.integer "occurrence_index"
    t.string "platform"
    t.jsonb "post_metrics", default: {}, null: false
    t.uuid "recurrence_series_id"
    t.datetime "scheduled_for", null: false
    t.integer "status", default: 0, null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.uuid "social_account_id"
    t.uuid "media_asset_id"
    t.string "external_post_id"
    t.string "external_post_url"
    t.text "publish_error"
    t.datetime "publish_started_at"
    t.datetime "published_at"
    t.jsonb "thread_replies", default: [], null: false
    t.jsonb "thread_post_ids", default: [], null: false
    t.uuid "slack_amplification_id"
    t.jsonb "publishing_state", default: {}, null: false
    t.text "publishing_alt_text"
    t.jsonb "youtube_options", default: {}, null: false
    t.uuid "draft_id"
    t.string "idempotency_key", limit: 255
    t.jsonb "media_items", default: [], null: false
    t.datetime "imported_at"
    t.index ["assigned_to_id"], name: "index_calendar_events_on_assigned_to_id"
    t.index ["campaign_id"], name: "index_calendar_events_on_campaign_id"
    t.index ["draft_id"], name: "index_calendar_events_on_draft_id"
    t.index ["integration_id"], name: "index_calendar_events_on_integration_id"
    t.index ["linkedin_post_id"], name: "index_calendar_events_on_linkedin_post_id"
    t.index ["media_asset_id"], name: "index_calendar_events_on_media_asset_id"
    t.index ["recurrence_series_id", "occurrence_index"], name: "index_calendar_events_on_series_id_and_occurrence_index", unique: true, where: "(recurrence_series_id IS NOT NULL)"
    t.index ["recurrence_series_id"], name: "index_calendar_events_on_recurrence_series_id"
    t.index ["slack_amplification_id"], name: "index_calendar_events_on_slack_amplification_id"
    t.index ["social_account_id"], name: "index_calendar_events_on_social_account_id"
    t.index ["status", "scheduled_for"], name: "index_calendar_events_due_for_publishing", where: "(social_account_id IS NOT NULL)"
    t.index ["user_id"], name: "index_calendar_events_on_user_id"
    t.index ["workspace_id", "idempotency_key"], name: "index_calendar_events_on_workspace_id_and_idempotency_key", unique: true, where: "(idempotency_key IS NOT NULL)"
    t.index ["workspace_id", "platform", "external_post_id"], name: "index_calendar_events_on_imported_post", unique: true, where: "(imported_at IS NOT NULL)"
    t.index ["workspace_id", "scheduled_for"], name: "index_calendar_events_on_workspace_id_and_scheduled_for"
    t.index ["workspace_id", "status"], name: "index_calendar_events_on_workspace_id_and_status"
    t.index ["workspace_id"], name: "index_calendar_events_on_workspace_id"
  end

  create_table "campaign_assignments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "campaign_id", null: false
    t.datetime "created_at", null: false
    t.uuid "user_id", null: false
    t.index ["campaign_id", "user_id"], name: "index_campaign_assignments_on_campaign_id_and_user_id", unique: true
    t.index ["campaign_id"], name: "index_campaign_assignments_on_campaign_id"
    t.index ["user_id"], name: "index_campaign_assignments_on_user_id"
  end

  create_table "campaign_icps", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "campaign_id", null: false
    t.datetime "created_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.uuid "icp_id", null: false
    t.datetime "updated_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.index ["campaign_id", "icp_id"], name: "index_campaign_icps_on_campaign_id_and_icp_id", unique: true
    t.index ["campaign_id"], name: "index_campaign_icps_on_campaign_id"
    t.index ["icp_id"], name: "index_campaign_icps_on_icp_id"
  end

  create_table "campaign_industries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "campaign_id", null: false
    t.datetime "created_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.uuid "industry_id", null: false
    t.datetime "updated_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.index ["campaign_id", "industry_id"], name: "index_campaign_industries_on_campaign_id_and_industry_id", unique: true
    t.index ["campaign_id"], name: "index_campaign_industries_on_campaign_id"
    t.index ["industry_id"], name: "index_campaign_industries_on_industry_id"
  end

  create_table "campaign_products", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "campaign_id", null: false
    t.datetime "created_at", null: false
    t.uuid "product_id", null: false
    t.datetime "updated_at", null: false
    t.index ["campaign_id", "product_id"], name: "index_campaign_products_on_campaign_id_and_product_id", unique: true
    t.index ["campaign_id"], name: "index_campaign_products_on_campaign_id"
    t.index ["product_id"], name: "index_campaign_products_on_product_id"
  end

  create_table "campaign_rss_feeds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "campaign_id", null: false
    t.datetime "created_at", null: false
    t.uuid "rss_feed_id", null: false
    t.datetime "updated_at", null: false
    t.index ["campaign_id", "rss_feed_id"], name: "index_campaign_rss_feeds_on_campaign_id_and_rss_feed_id", unique: true
    t.index ["campaign_id"], name: "index_campaign_rss_feeds_on_campaign_id"
    t.index ["rss_feed_id"], name: "index_campaign_rss_feeds_on_rss_feed_id"
  end

  create_table "campaign_teams", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "campaign_id", null: false
    t.datetime "created_at", null: false
    t.uuid "team_id", null: false
    t.datetime "updated_at", null: false
    t.index ["campaign_id", "team_id"], name: "index_campaign_teams_on_campaign_id_and_team_id", unique: true
    t.index ["campaign_id"], name: "index_campaign_teams_on_campaign_id"
    t.index ["team_id"], name: "index_campaign_teams_on_team_id"
  end

  create_table "campaigns", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "campaign_duration_days"
    t.integer "campaign_length_type", default: 0, null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_id"
    t.text "description"
    t.date "end_date"
    t.jsonb "messaging_snippets", default: []
    t.text "platforms", default: [], array: true
    t.integer "purpose", default: 0, null: false
    t.date "start_date"
    t.integer "status", default: 0, null: false
    t.text "tags", default: [], array: true
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["created_by_id"], name: "index_campaigns_on_created_by_id"
    t.index ["workspace_id", "status"], name: "index_campaigns_on_workspace_id_and_status"
    t.index ["workspace_id"], name: "index_campaigns_on_workspace_id"
  end

  create_table "checklist_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.string "item_key", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["user_id", "workspace_id", "item_key"], name: "idx_checklist_items_unique", unique: true
    t.index ["user_id"], name: "index_checklist_items_on_user_id"
    t.index ["workspace_id"], name: "index_checklist_items_on_workspace_id"
  end

  create_table "comment_campaign_contacts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "comment_campaign_id", null: false
    t.uuid "social_account_id"
    t.string "comment_id", null: false
    t.string "author_key", null: false
    t.string "name"
    t.string "person_id"
    t.string "last_message_id"
    t.string "error"
    t.string "status", default: "pending", null: false
    t.boolean "followed"
    t.datetime "commented_at", null: false
    t.datetime "replied_at"
    t.datetime "delivered_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["comment_campaign_id", "author_key"], name: "index_comment_contacts_on_campaign_and_author", unique: true
    t.index ["social_account_id", "comment_id"], name: "index_comment_contacts_on_account_and_comment", unique: true
    t.index ["social_account_id", "person_id"], name: "index_comment_contacts_on_account_and_person"
    t.index ["status", "updated_at"], name: "index_comment_contacts_on_status_and_updated_at"
  end

  create_table "comment_campaigns", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "social_account_id"
    t.uuid "created_by_id"
    t.string "name", null: false
    t.boolean "enabled", default: false, null: false
    t.datetime "enabled_at"
    t.string "post_external_id"
    t.string "post_title"
    t.string "post_url"
    t.string "keywords", default: [], null: false, array: true
    t.string "match_mode", default: "contains", null: false
    t.string "asks", default: [], null: false, array: true
    t.boolean "wait_for_reply", default: false, null: false
    t.text "opening_message"
    t.text "follow_message"
    t.text "message"
    t.text "public_reply"
    t.string "link_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_comment_campaigns_on_created_by_id"
    t.index ["social_account_id"], name: "index_comment_campaigns_on_social_account_id"
    t.index ["workspace_id"], name: "index_comment_campaigns_on_workspace_id"
  end

  create_table "company_conversations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "company_mailbox_id", null: false
    t.string "external_id", null: false
    t.string "peer", null: false
    t.datetime "last_activity_at", null: false
    t.datetime "last_inbound_at"
    t.jsonb "read_through", default: {}, null: false
    t.string "kind", default: "messages", null: false
    t.string "title"
    t.string "url"
    t.string "name"
    t.string "avatar"
    t.index ["company_mailbox_id", "external_id"], name: "idx_on_company_mailbox_id_external_id_d6b92fed5c", unique: true
    t.index ["company_mailbox_id"], name: "index_company_conversations_on_company_mailbox_id"
  end

  create_table "company_mailboxes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "social_account_id", null: false
    t.string "platform", null: false
    t.string "external_id", null: false
    t.uuid "readers", default: [], null: false, array: true
    t.uuid "responders", default: [], null: false, array: true
    t.jsonb "checkpoint", default: {}, null: false
    t.datetime "last_sync_at"
    t.datetime "retry_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["platform", "external_id"], name: "index_company_mailboxes_on_platform_and_external_id", unique: true
    t.index ["social_account_id"], name: "index_company_mailboxes_on_social_account_id", unique: true
    t.index ["workspace_id"], name: "index_company_mailboxes_on_workspace_id"
  end

  create_table "company_messages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "company_conversation_id", null: false
    t.string "external_id"
    t.string "request_id"
    t.uuid "author_id"
    t.string "direction", null: false
    t.string "outcome", null: false
    t.text "encrypted_body"
    t.string "encrypted_body_iv"
    t.datetime "occurred_at", null: false
    t.string "sender"
    t.string "avatar"
    t.index ["company_conversation_id", "external_id"], name: "idx_on_company_conversation_id_external_id_95c70a7922", unique: true
    t.index ["company_conversation_id", "request_id"], name: "idx_on_company_conversation_id_request_id_08c5390f86", unique: true
    t.index ["company_conversation_id"], name: "index_company_messages_on_company_conversation_id"
  end

  create_table "compose_prompts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "body", null: false
    t.uuid "campaign_id"
    t.string "category", default: "custom", null: false
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.text "instructions"
    t.boolean "is_system", default: false, null: false
    t.integer "position", default: 0, null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.text "variables", default: [], array: true
    t.uuid "workspace_id"
    t.index ["campaign_id"], name: "index_compose_prompts_on_campaign_id"
    t.index ["created_by_id"], name: "index_compose_prompts_on_created_by_id"
    t.index ["is_system", "position"], name: "index_compose_prompts_on_is_system_and_position"
    t.index ["workspace_id"], name: "index_compose_prompts_on_workspace_id"
  end

  create_table "context_entries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "agent_run_id"
    t.datetime "approved_at"
    t.uuid "approved_by_id"
    t.uuid "author_id"
    t.text "body", null: false
    t.decimal "confidence", precision: 4, scale: 3
    t.datetime "created_at", null: false
    t.string "created_by_agent"
    t.uuid "created_by_id"
    t.datetime "expires_at"
    t.string "fingerprint", null: false
    t.string "kind", null: false
    t.datetime "retired_at"
    t.string "retired_reason"
    t.string "source_ref"
    t.string "source_type", null: false
    t.string "status", default: "active", null: false
    t.uuid "supersedes_id"
    t.string "title"
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["agent_run_id"], name: "index_context_entries_on_agent_run_id"
    t.index ["approved_by_id"], name: "index_context_entries_on_approved_by_id"
    t.index ["author_id"], name: "index_context_entries_on_author_id"
    t.index ["created_by_id"], name: "index_context_entries_on_created_by_id"
    t.index ["workspace_id", "source_type", "source_ref"], name: "index_context_entries_on_source"
    t.index ["supersedes_id"], name: "index_context_entries_on_supersedes_id"
    t.index ["workspace_id", "fingerprint"], name: "index_context_entries_on_workspace_id_and_fingerprint"
    t.index ["workspace_id", "status", "kind"], name: "index_context_entries_on_workspace_id_and_status_and_kind"
  end

  create_table "context_entry_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "action", null: false
    t.string "actor_id"
    t.string "actor_type", null: false
    t.uuid "agent_run_id"
    t.uuid "context_entry_id", null: false
    t.datetime "created_at", null: false
    t.text "note"
    t.uuid "workspace_id", null: false
    t.index ["agent_run_id"], name: "index_context_entry_events_on_agent_run_id"
    t.index ["context_entry_id"], name: "index_context_entry_events_on_context_entry_id"
    t.index ["workspace_id", "created_at"], name: "index_context_entry_events_on_workspace_id_and_created_at"
  end

  create_table "domain_verifications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "domain", null: false
    t.datetime "updated_at", null: false
    t.string "verification_token", null: false
    t.datetime "verified_at"
    t.uuid "workspace_id", null: false
    t.index ["verification_token"], name: "index_domain_verifications_on_verification_token", unique: true
    t.index ["workspace_id"], name: "index_domain_verifications_on_workspace_id", unique: true
  end

  create_table "drafts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "campaign_id"
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.jsonb "link_settings", default: {}, null: false
    t.string "platform"
    t.datetime "scheduled_for"
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.jsonb "variants", default: {}, null: false
    t.uuid "media_asset_id"
    t.boolean "fit_media_sizes", default: true, null: false
    t.jsonb "media_items", default: [], null: false
    t.string "approval_state", default: "none", null: false
    t.uuid "automation_run_id"
    t.jsonb "schedule_suggestion", default: {}, null: false
    t.index ["agent_run_id"], name: "index_drafts_on_agent_run_id"
    t.index ["automation_run_id"], name: "index_drafts_on_automation_run_id"
    t.index ["campaign_id"], name: "index_drafts_on_campaign_id"
    t.index ["media_asset_id"], name: "index_drafts_on_media_asset_id"
    t.index ["scheduled_for"], name: "index_drafts_on_scheduled_for", where: "(scheduled_for IS NOT NULL)"
    t.uuid "newsletter_key_id"
    t.uuid "newsletter_account_id"
    t.uuid "agent_run_id"
    t.uuid "approved_by_id"
    t.datetime "approval_decided_at"
    t.text "approval_note"
    t.index ["approved_by_id"], name: "index_drafts_on_approved_by_id"
    t.index ["user_id"], name: "index_drafts_on_user_id"
    t.index ["workspace_id", "approval_state"], name: "index_drafts_waiting_for_approval", where: "((approval_state)::text = 'waiting'::text)"
    t.index ["workspace_id", "user_id"], name: "index_drafts_on_workspace_id_and_user_id"
    t.index ["workspace_id"], name: "index_drafts_on_workspace_id"
  end

  create_table "email_confirmation_tokens", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "token", null: false
    t.datetime "used_at"
    t.uuid "user_id", null: false
    t.index ["token"], name: "index_email_confirmation_tokens_on_token", unique: true
    t.index ["user_id"], name: "index_email_confirmation_tokens_on_user_id"
  end

  create_table "extension_analytics_snapshots", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "collected_at", null: false
    t.datetime "created_at", null: false
    t.jsonb "data", default: {}, null: false
    t.string "extension_version"
    t.uuid "extension_token_id", null: false
    t.string "linkedin_page_url"
    t.string "snapshot_type", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["extension_token_id"], name: "index_extension_analytics_snapshots_on_extension_token_id"
    t.index ["user_id", "snapshot_type", "collected_at"], name: "idx_ext_analytics_user_type_collected"
    t.index ["user_id"], name: "index_extension_analytics_snapshots_on_user_id"
    t.index ["workspace_id", "snapshot_type"], name: "idx_ext_analytics_workspace_type"
    t.index ["workspace_id"], name: "index_extension_analytics_snapshots_on_workspace_id"
  end

  create_table "extension_tokens", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "extension_version"
    t.datetime "last_used_at"
    t.jsonb "metadata", default: {}, null: false
    t.string "token"
    t.string "token_digest"
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["token"], name: "index_extension_tokens_on_token", unique: true
    t.index ["token_digest"], name: "index_extension_tokens_on_token_digest", unique: true
    t.index ["user_id", "expires_at"], name: "index_extension_tokens_on_user_id_and_expires_at"
    t.index ["user_id"], name: "index_extension_tokens_on_user_id"
    t.index ["workspace_id"], name: "index_extension_tokens_on_workspace_id"
  end

  create_table "feature_flag_overrides", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "enabled", default: true, null: false
    t.string "flag_name", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["flag_name"], name: "index_feature_flag_overrides_on_flag_name"
    t.index ["workspace_id", "flag_name"], name: "index_feature_flag_overrides_on_workspace_id_and_flag_name", unique: true
    t.index ["workspace_id"], name: "index_feature_flag_overrides_on_workspace_id"
  end

  create_table "feature_usages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "count", default: 0, null: false
    t.datetime "created_at", null: false
    t.string "feature", null: false
    t.string "period", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id"
    t.uuid "workspace_id", null: false
    t.index ["user_id"], name: "index_feature_usages_on_user_id"
    t.index ["workspace_id", "user_id", "feature", "period"], name: "idx_feature_usages_unique", unique: true
    t.index ["workspace_id"], name: "index_feature_usages_on_workspace_id"
  end

  create_table "feed_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.string "source_type", null: false
    t.uuid "source_id"
    t.string "url", null: false
    t.string "canonical_url", null: false
    t.string "title"
    t.text "body_text"
    t.string "site_name"
    t.text "description"
    t.string "image_source_url"
    t.integer "image_width"
    t.integer "image_height"
    t.text "quote"
    t.string "note"
    t.jsonb "additional_clips", default: [], null: false
    t.string "clip_origin"
    t.string "status", default: "pending", null: false
    t.uuid "submitted_by_id"
    t.uuid "approved_by_id"
    t.datetime "approved_at"
    t.uuid "dismissed_by_id"
    t.datetime "dismissed_at"
    t.uuid "pinned_by_id"
    t.datetime "pinned_at"
    t.string "image_alt"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["source_type", "source_id"], name: "index_feed_items_on_source_type_and_source_id"
    t.index ["submitted_by_id"], name: "index_feed_items_on_submitted_by_id"
    t.index ["workspace_id", "canonical_url"], name: "index_feed_items_on_workspace_and_canonical_url", unique: true, where: "((status)::text <> 'dismissed'::text)"
    t.index ["workspace_id", "status", "created_at"], name: "index_feed_items_on_workspace_id_and_status_and_created_at", order: { created_at: :desc }
  end

  create_table "figma_connections", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "encrypted_access_token"
    t.string "encrypted_access_token_iv"
    t.string "encrypted_refresh_token"
    t.string "encrypted_refresh_token_iv"
    t.string "figma_user_id"
    t.string "handle"
    t.datetime "token_expires_at"
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["user_id"], name: "index_figma_connections_on_user_id"
    t.index ["workspace_id", "user_id"], name: "index_figma_connections_on_workspace_id_and_user_id", unique: true
    t.index ["workspace_id"], name: "index_figma_connections_on_workspace_id"
  end

  create_table "follower_snapshots", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "connection_count"
    t.datetime "created_at", null: false
    t.integer "follower_count", default: 0, null: false
    t.uuid "integration_id"
    t.jsonb "metadata", default: {}, null: false
    t.string "platform", default: "linkedin", null: false
    t.date "snapshot_date", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["integration_id", "snapshot_date"], name: "index_follower_snapshots_on_integration_id_and_snapshot_date", unique: true
    t.index ["integration_id"], name: "index_follower_snapshots_on_integration_id"
    t.index ["workspace_id", "platform", "snapshot_date"], name: "idx_follower_snapshots_on_workspace_platform_date"
    t.index ["workspace_id"], name: "index_follower_snapshots_on_workspace_id"
  end

  create_table "goals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "user_id", null: false
    t.string "kind", null: false
    t.integer "target", null: false
    t.string "period", null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_goals_on_user_id"
    t.index ["workspace_id", "user_id"], name: "index_goals_active_per_person", where: "(archived_at IS NULL)"
  end

  create_table "google_font_files", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "family", null: false
    t.string "style", null: false
    t.datetime "updated_at", null: false
    t.integer "weight", null: false
    t.index ["family", "weight", "style"], name: "index_google_font_files_on_family_and_weight_and_style", unique: true
  end

  create_table "icps", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_id"
    t.jsonb "criteria", default: {}, null: false
    t.text "description"
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["created_by_id"], name: "index_icps_on_created_by_id"
    t.index ["workspace_id", "name"], name: "index_icps_on_workspace_id_and_name"
    t.index ["workspace_id"], name: "index_icps_on_workspace_id"
  end

  create_table "incentive_rewards", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.jsonb "metadata", default: {}, null: false
    t.string "name", null: false
    t.integer "point_cost", null: false
    t.integer "quantity_available"
    t.integer "quantity_redeemed", default: 0, null: false
    t.string "reward_type", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["workspace_id"], name: "index_incentive_rewards_on_workspace_id"
  end

  create_table "industries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_id"
    t.jsonb "criteria", default: {}, null: false
    t.text "description"
    t.string "name", null: false
    t.uuid "workspace_id", null: false
    t.index ["created_by_id"], name: "index_industries_on_created_by_id"
    t.index ["workspace_id", "name"], name: "index_industries_on_workspace_id_and_name", unique: true
    t.index ["workspace_id"], name: "index_industries_on_workspace_id"
  end

  create_table "integrations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "connected_at"
    t.datetime "created_at", null: false
    t.text "encrypted_access_token"
    t.string "encrypted_access_token_iv"
    t.text "encrypted_refresh_token"
    t.string "encrypted_refresh_token_iv"
    t.string "integration_type"
    t.datetime "last_sync_at"
    t.string "platform", null: false
    t.jsonb "platform_settings", default: {}, null: false
    t.text "scopes", default: [], array: true
    t.integer "status", default: 0, null: false
    t.datetime "token_expires_at"
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["status"], name: "index_integrations_on_status"
    t.index ["user_id", "platform"], name: "index_integrations_on_user_id_and_platform"
    t.index ["user_id"], name: "index_integrations_on_user_id"
    t.index ["workspace_id", "platform"], name: "index_integrations_on_workspace_id_and_platform"
    t.index ["workspace_id"], name: "index_integrations_on_workspace_id"
  end

  create_table "invoices", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.string "invoice_url"
    t.datetime "paid_at"
    t.datetime "period_end"
    t.datetime "period_start"
    t.integer "status", default: 0, null: false
    t.string "stripe_invoice_id"
    t.string "currency", default: "usd", null: false
    t.string "billing_type", default: "stripe", null: false
    t.text "description"
    t.date "due_date"
    t.string "po_number"
    t.string "payment_method"
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["billing_type"], name: "index_invoices_on_billing_type"
    t.index ["stripe_invoice_id"], name: "index_invoices_on_stripe_invoice_id", unique: true, where: "(stripe_invoice_id IS NOT NULL)"
    t.index ["workspace_id", "created_at"], name: "index_invoices_on_workspace_id_and_created_at"
    t.index ["workspace_id"], name: "index_invoices_on_workspace_id"
  end

  create_table "jwt_denylists", force: :cascade do |t|
    t.datetime "exp", null: false
    t.string "jti", null: false
    t.index ["jti"], name: "index_jwt_denylists_on_jti", unique: true
  end

  create_table "mention_profiles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "created_by_id"
    t.string "source_key", null: false
    t.string "name", null: false
    t.string "kind", default: "person", null: false
    t.string "avatar_url"
    t.string "linkedin_urn"
    t.string "linkedin_name"
    t.string "twitter_handle"
    t.string "bluesky_handle"
    t.string "bluesky_did"
    t.string "threads_username"
    t.string "instagram_username"
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "last_used_at"], name: "index_mention_profiles_on_workspace_id_and_last_used_at"
    t.index ["workspace_id", "source_key"], name: "index_mention_profiles_on_workspace_id_and_source_key", unique: true
  end

  create_table "notification_preferences", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "preferences", default: {}, null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["user_id", "workspace_id"], name: "index_notification_preferences_on_user_id_and_workspace_id", unique: true
    t.index ["user_id"], name: "index_notification_preferences_on_user_id"
    t.index ["workspace_id"], name: "index_notification_preferences_on_workspace_id"
  end

  create_table "notifications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.jsonb "data", default: {}, null: false
    t.string "notification_type", null: false
    t.datetime "read_at"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["user_id", "created_at"], name: "index_notifications_on_user_id_and_created_at"
    t.index ["user_id", "workspace_id", "read_at"], name: "index_notifications_on_user_id_and_workspace_id_and_read_at"
    t.index ["user_id"], name: "index_notifications_on_user_id"
    t.index ["workspace_id"], name: "index_notifications_on_workspace_id"
  end

  create_table "oauth_tokens", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "encrypted_access_token"
    t.string "encrypted_access_token_iv"
    t.text "encrypted_refresh_token"
    t.string "encrypted_refresh_token_iv"
    t.datetime "expires_at"
    t.string "provider", null: false
    t.string "scopes"
    t.string "uid", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["provider", "uid"], name: "index_oauth_tokens_on_provider_and_uid", unique: true
    t.index ["user_id", "provider"], name: "index_oauth_tokens_on_user_id_and_provider", unique: true
    t.index ["user_id"], name: "index_oauth_tokens_on_user_id"
  end

  create_table "onboarding_states", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.jsonb "steps", default: {}, null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["user_id", "workspace_id"], name: "index_onboarding_states_on_user_id_and_workspace_id", unique: true
    t.index ["user_id"], name: "index_onboarding_states_on_user_id"
    t.index ["workspace_id"], name: "index_onboarding_states_on_workspace_id"
  end

  create_table "page_views", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.string "pixel_id", null: false
    t.string "referrer"
    t.string "referrer_source"
    t.string "url", null: false
    t.string "user_agent"
    t.string "visitor_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["pixel_id"], name: "index_page_views_on_pixel_id"
    t.index ["visitor_id"], name: "index_page_views_on_visitor_id"
    t.index ["workspace_id", "created_at"], name: "index_page_views_on_workspace_id_and_created_at"
    t.index ["workspace_id", "referrer_source"], name: "index_page_views_on_workspace_id_and_referrer_source"
    t.index ["workspace_id"], name: "index_page_views_on_workspace_id"
  end

  create_table "pixel_configs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "domain", null: false
    t.boolean "is_active", default: true, null: false
    t.string "pixel_id", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["pixel_id"], name: "index_pixel_configs_on_pixel_id", unique: true
    t.index ["workspace_id", "domain"], name: "index_pixel_configs_on_workspace_id_and_domain"
    t.index ["workspace_id"], name: "index_pixel_configs_on_workspace_id"
  end

  create_table "point_entries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "user_id", null: false
    t.string "kind", null: false
    t.integer "points", null: false
    t.integer "quantity", default: 1, null: false
    t.string "key", null: false
    t.string "source_type"
    t.uuid "source_id"
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.index ["source_type", "source_id"], name: "index_point_entries_on_source_type_and_source_id"
    t.index ["user_id"], name: "index_point_entries_on_user_id"
    t.index ["workspace_id", "key"], name: "index_point_entries_on_workspace_id_and_key", unique: true
    t.index ["workspace_id", "occurred_at"], name: "index_point_entries_on_workspace_id_and_occurred_at"
  end

  create_table "point_redemptions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "admin_notes"
    t.datetime "approved_at"
    t.uuid "approved_by_id"
    t.datetime "created_at", null: false
    t.datetime "fulfilled_at"
    t.uuid "incentive_reward_id", null: false
    t.jsonb "metadata", default: {}, null: false
    t.integer "points_spent", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id"
    t.uuid "workspace_id", null: false
    t.index ["approved_by_id"], name: "index_point_redemptions_on_approved_by_id"
    t.index ["incentive_reward_id"], name: "index_point_redemptions_on_incentive_reward_id"
    t.index ["user_id"], name: "index_point_redemptions_on_user_id"
    t.index ["workspace_id"], name: "index_point_redemptions_on_workspace_id"
  end

  create_table "post_preview_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "calendar_event_id", null: false
    t.uuid "workspace_id", null: false
    t.string "token", null: false
    t.uuid "created_by_id"
    t.datetime "revoked_at"
    t.datetime "last_viewed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["calendar_event_id"], name: "index_post_preview_links_one_active_per_event", unique: true, where: "(revoked_at IS NULL)"
    t.index ["token"], name: "index_post_preview_links_on_token", unique: true
    t.index ["workspace_id"], name: "index_post_preview_links_on_workspace_id"
  end

  create_table "posting_windows", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.string "name", null: false
    t.integer "start_minute", null: false
    t.integer "end_minute", null: false
    t.integer "days", default: [], null: false, array: true
    t.string "timing_mode", default: "fixed_times", null: false
    t.integer "fixed_times", default: [], null: false, array: true
    t.integer "max_posts"
    t.integer "min_gap_minutes"
    t.string "platforms", default: [], null: false, array: true
    t.uuid "team_id"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "position"], name: "index_posting_windows_on_workspace_id_and_position"
  end

  create_table "product_memberships", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "product_id", null: false
    t.uuid "user_id", null: false
    t.index ["product_id", "user_id"], name: "index_product_memberships_on_product_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_product_memberships_on_user_id"
  end

  create_table "products", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_id"
    t.text "description"
    t.jsonb "metadata", default: {}
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["created_by_id"], name: "index_products_on_created_by_id"
    t.index ["workspace_id", "name"], name: "index_products_on_workspace_id_and_name"
    t.index ["workspace_id"], name: "index_products_on_workspace_id"
  end

  create_table "prompt_evals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "prompt_name", null: false
    t.integer "version", null: false
    t.integer "baseline_version"
    t.string "status", default: "running", null: false
    t.jsonb "cases", default: [], null: false
    t.jsonb "summary", default: {}, null: false
    t.decimal "cost_usd", precision: 12, scale: 6, default: "0.0", null: false
    t.text "error"
    t.uuid "started_by_id"
    t.uuid "accepted_by_id"
    t.datetime "accepted_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["accepted_by_id"], name: "index_prompt_evals_on_accepted_by_id"
    t.index ["prompt_name", "version"], name: "index_prompt_evals_on_prompt_name_and_version"
    t.index ["started_by_id"], name: "index_prompt_evals_on_started_by_id"
  end

  create_table "recurrence_series", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "end_type", null: false
    t.date "ends_on"
    t.string "frequency", null: false
    t.integer "interval", default: 1, null: false
    t.integer "occurrences"
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.integer "days_of_week", default: [], array: true
    t.index ["workspace_id"], name: "index_recurrence_series_on_workspace_id"
  end

  create_table "referrals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "referred_user_id", null: false
    t.uuid "referrer_id", null: false
    t.datetime "rewarded_at"
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["referred_user_id"], name: "index_referrals_on_referred_user_id"
    t.index ["referrer_id", "referred_user_id"], name: "index_referrals_on_referrer_id_and_referred_user_id", unique: true
    t.index ["referrer_id"], name: "index_referrals_on_referrer_id"
  end

  create_table "rss_feed_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "asset_id"
    t.string "author"
    t.datetime "created_at", null: false
    t.text "description"
    t.string "guid", null: false
    t.datetime "og_fetched_at"
    t.string "og_image_url"
    t.datetime "published_at"
    t.uuid "rss_feed_id", null: false
    t.string "title"
    t.datetime "updated_at", null: false
    t.string "url", null: false
    t.uuid "workspace_id", null: false
    t.index ["asset_id"], name: "index_rss_feed_items_on_asset_id"
    t.index ["rss_feed_id", "guid"], name: "index_rss_feed_items_on_rss_feed_id_and_guid", unique: true
    t.index ["rss_feed_id"], name: "index_rss_feed_items_on_rss_feed_id"
    t.index ["workspace_id", "published_at"], name: "index_rss_feed_items_on_workspace_id_and_published_at"
  end

  create_table "rss_feeds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "creator_id"
    t.string "error_message"
    t.datetime "last_synced_at"
    t.string "name"
    t.integer "sync_status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "url", null: false
    t.uuid "workspace_id", null: false
    t.index ["creator_id"], name: "index_rss_feeds_on_creator_id"
    t.index ["workspace_id", "url"], name: "index_rss_feeds_on_workspace_id_and_url", unique: true
    t.index ["workspace_id"], name: "index_rss_feeds_on_workspace_id"
  end

  create_table "scheduled_engagements", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "actor_id"
    t.string "actor_name", null: false
    t.text "body"
    t.uuid "calendar_event_id", null: false
    t.datetime "created_at", null: false
    t.integer "delay_minutes", null: false
    t.string "kind", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_scheduled_engagements_on_actor_id"
    t.index ["calendar_event_id", "actor_id", "kind"], name: "idx_engagement_once", unique: true
    t.index ["status", "updated_at"], name: "index_scheduled_engagements_on_status_and_updated_at"
  end

  create_table "short_link_clicks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "bot", default: false, null: false
    t.datetime "clicked_at", null: false
    t.string "device", default: "other", null: false
    t.string "network", null: false
    t.string "referrer_host"
    t.uuid "short_link_id", null: false
    t.uuid "workspace_id", null: false
    t.string "country", limit: 2
    t.string "source"
    t.string "visitor_hash"
    t.index ["short_link_id", "clicked_at"], name: "index_short_link_clicks_on_short_link_id_and_clicked_at"
    t.index ["workspace_id", "clicked_at"], name: "index_short_link_clicks_on_workspace_id_and_clicked_at"
  end

  create_table "short_link_domains", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "certificate_issued_at"
    t.datetime "created_at", null: false
    t.citext "hostname", null: false
    t.datetime "last_checked_at"
    t.string "last_error"
    t.string "status", default: "pending_dns", null: false
    t.datetime "updated_at", null: false
    t.string "verification_token", null: false
    t.datetime "verified_at"
    t.uuid "workspace_id", null: false
    t.string "purpose", default: "short_links", null: false
    t.index ["hostname"], name: "index_short_link_domains_on_hostname", unique: true
    t.index ["status"], name: "index_short_link_domains_on_status"
    t.index ["workspace_id"], name: "index_short_link_domains_on_workspace_id"
  end

  create_table "short_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "calendar_event_id"
    t.string "code", null: false
    t.datetime "created_at", null: false
    t.text "destination_url", null: false
    t.datetime "disabled_at"
    t.string "disabled_reason"
    t.string "host", null: false
    t.string "network", null: false
    t.uuid "short_link_domain_id"
    t.text "target_url", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.uuid "bio_item_id"
    t.index ["bio_item_id"], name: "index_short_links_on_bio_item_id"
    t.index ["calendar_event_id"], name: "index_short_links_on_calendar_event_id"
    t.index ["host", "code"], name: "index_short_links_on_host_and_code", unique: true
    t.index ["short_link_domain_id"], name: "index_short_links_on_short_link_domain_id"
    t.index ["workspace_id", "created_at"], name: "index_short_links_on_workspace_id_and_created_at"
  end

  create_table "slack_amplifications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "user_id", null: false
    t.string "team_id", null: false
    t.string "channel_id", null: false
    t.text "message", null: false
    t.string "status", default: "pending", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "index_slack_amplifications_on_status"
    t.index ["user_id"], name: "index_slack_amplifications_on_user_id"
    t.index ["workspace_id"], name: "index_slack_amplifications_on_workspace_id"
  end

  create_table "slack_channel_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "team_id", null: false
    t.string "channel_id", null: false
    t.uuid "workspace_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id", "channel_id"], name: "index_slack_channel_links_on_team_id_and_channel_id", unique: true
    t.index ["workspace_id"], name: "index_slack_channel_links_on_workspace_id"
  end

  create_table "social_accounts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "user_id", null: false
    t.uuid "integration_id", null: false
    t.string "platform", null: false
    t.string "account_type", null: false
    t.string "external_id", null: false
    t.string "name", null: false
    t.string "handle"
    t.string "avatar_url"
    t.text "encrypted_access_token"
    t.string "encrypted_access_token_iv"
    t.integer "status", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "min_gap_minutes"
    t.index ["integration_id", "external_id"], name: "index_social_accounts_on_integration_id_and_external_id", unique: true
    t.index ["user_id"], name: "index_social_accounts_on_user_id"
    t.index ["workspace_id", "platform"], name: "index_social_accounts_on_workspace_id_and_platform"
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.text "channel"
    t.datetime "created_at", null: false
    t.text "payload"
    t.bigint "channel_hash", null: false
    t.index ["channel"], name: "index_solid_cable_messages_on_channel"
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.integer "byte_size", null: false
    t.datetime "created_at", null: false
    t.binary "key", null: false
    t.bigint "key_hash", null: false
    t.binary "value", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.string "concurrency_key", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_by_concurrency"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_expiry"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "active_job_id"
    t.text "arguments"
    t.string "class_name", null: false
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "finished_at"
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at"
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_on_queue_name_and_finished_at"
    t.index ["scheduled_at"], name: "index_solid_queue_jobs_on_scheduled_at"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "queue_name", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hostname"
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.text "metadata"
    t.string "name"
    t.integer "pid", null: false
    t.bigint "supervisor_id"
    t.datetime "updated_at", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.datetime "run_at", null: false
    t.string "task_key", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.text "arguments"
    t.string "class_name"
    t.string "command", limit: 2048
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "priority", default: 0
    t.string "queue_name"
    t.string "schedule", null: false
    t.boolean "static", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 1, null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "studio_renders", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "studio_template_id", null: false
    t.uuid "asset_id", null: false
    t.uuid "created_by_id"
    t.jsonb "values", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "rss_feed_item_id"
    t.index ["asset_id"], name: "index_studio_renders_on_asset_id"
    t.index ["created_by_id"], name: "index_studio_renders_on_created_by_id"
    t.index ["rss_feed_item_id"], name: "index_studio_renders_on_rss_feed_item_id"
    t.index ["studio_template_id", "created_at"], name: "index_studio_renders_on_studio_template_id_and_created_at"
    t.index ["studio_template_id"], name: "index_studio_renders_on_studio_template_id"
  end

  create_table "studio_templates", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.uuid "created_by_id"
    t.string "name", null: false
    t.string "status", default: "extracting", null: false
    t.jsonb "definition", default: {}, null: false
    t.jsonb "source_box"
    t.integer "schema_version", default: 1, null: false
    t.boolean "use_brand_kit", default: false, null: false
    t.string "failure_reason"
    t.string "ai_model"
    t.integer "renders_count", default: 0, null: false
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "origin", default: "screenshot", null: false
    t.text "prompt"
    t.jsonb "source_ref", default: {}, null: false
    t.index ["created_by_id"], name: "index_studio_templates_on_created_by_id"
    t.index ["workspace_id", "created_at"], name: "index_studio_templates_on_workspace_id_and_created_at"
    t.index ["workspace_id", "origin"], name: "index_studio_templates_on_workspace_id_and_origin"
    t.index ["workspace_id"], name: "index_studio_templates_on_workspace_id"
  end

  create_table "subscription_plans", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.jsonb "features", default: [], null: false
    t.jsonb "limits", default: {}, null: false
    t.string "name", null: false
    t.integer "price_per_user_cents", default: 0, null: false
    t.citext "slug", null: false
    t.string "stripe_price_id"
    t.string "stripe_product_id"
    t.datetime "archived_at"
    t.datetime "updated_at", null: false
    t.string "annual_stripe_price_id"
    t.integer "annual_price_cents"
    t.index ["active"], name: "index_subscription_plans_on_active"
    t.index ["slug"], name: "index_subscription_plans_on_slug", unique: true
  end

  create_table "support_ticket_messages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.uuid "support_ticket_id", null: false
    t.uuid "user_id"
    t.index ["support_ticket_id"], name: "index_support_ticket_messages_on_support_ticket_id"
    t.index ["user_id"], name: "index_support_ticket_messages_on_user_id"
  end

  create_table "support_tickets", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "status", default: 0, null: false
    t.string "subject", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["user_id", "created_at"], name: "index_support_tickets_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_support_tickets_on_user_id"
    t.index ["workspace_id", "status"], name: "index_support_tickets_on_workspace_id_and_status"
    t.index ["workspace_id"], name: "index_support_tickets_on_workspace_id"
  end

  create_table "team_memberships", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "team_id", null: false
    t.uuid "user_id", null: false
    t.index ["team_id", "user_id"], name: "index_team_memberships_on_team_id_and_user_id", unique: true
    t.index ["team_id"], name: "index_team_memberships_on_team_id"
    t.index ["user_id"], name: "index_team_memberships_on_user_id"
  end

  create_table "teams", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_id"
    t.text "description"
    t.jsonb "metadata", default: {}
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["created_by_id"], name: "index_teams_on_created_by_id"
    t.index ["workspace_id", "name"], name: "index_teams_on_workspace_id_and_name", unique: true
    t.index ["workspace_id"], name: "index_teams_on_workspace_id"
  end

  create_table "tracked_profiles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.uuid "added_by_id"
    t.jsonb "cached_metrics", default: {}, null: false
    t.uuid "campaign_id"
    t.string "compensation_model", default: "none", null: false
    t.decimal "compensation_rate", precision: 10, scale: 4, default: "0.0"
    t.datetime "connected_at"
    t.datetime "created_at", null: false
    t.string "display_name", null: false
    t.string "headline"
    t.string "invite_status", default: "pending"
    t.string "invite_token"
    t.datetime "invited_at"
    t.datetime "last_synced_at"
    t.string "linkedin_urn"
    t.string "linkedin_username"
    t.jsonb "metadata", default: {}, null: false
    t.string "photo_url"
    t.string "profile_type", null: false
    t.string "profile_url"
    t.datetime "updated_at", null: false
    t.uuid "user_id"
    t.uuid "workspace_id", null: false
    t.index ["added_by_id"], name: "index_tracked_profiles_on_added_by_id"
    t.index ["campaign_id"], name: "index_tracked_profiles_on_campaign_id"
    t.index ["invite_token"], name: "index_tracked_profiles_on_invite_token", unique: true, where: "(invite_token IS NOT NULL)"
    t.index ["user_id"], name: "index_tracked_profiles_on_user_id"
    t.index ["workspace_id", "linkedin_urn"], name: "index_tracked_profiles_on_workspace_id_and_linkedin_urn", unique: true, where: "(linkedin_urn IS NOT NULL)"
    t.index ["workspace_id"], name: "index_tracked_profiles_on_workspace_id"
  end

  create_table "usage_quotas", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "limits", default: {}, null: false
    t.uuid "subscription_plan_id", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["subscription_plan_id"], name: "index_usage_quotas_on_subscription_plan_id"
    t.index ["workspace_id"], name: "index_usage_quotas_on_workspace_id", unique: true
  end

  create_table "user_achievements", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "achievement_type", null: false
    t.datetime "created_at", null: false
    t.datetime "earned_at", null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["user_id", "workspace_id", "achievement_type"], name: "idx_user_achievements_unique", unique: true
    t.index ["user_id"], name: "index_user_achievements_on_user_id"
    t.index ["workspace_id"], name: "index_user_achievements_on_workspace_id"
  end

  create_table "user_point_balances", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "total_earned", default: 0, null: false
    t.integer "total_redeemed", default: 0, null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["user_id", "workspace_id"], name: "index_user_point_balances_on_user_id_and_workspace_id", unique: true
    t.index ["user_id"], name: "index_user_point_balances_on_user_id"
    t.index ["workspace_id"], name: "index_user_point_balances_on_workspace_id"
  end

  create_table "user_streaks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "current_streak", default: 0, null: false
    t.date "last_active_date"
    t.integer "longest_streak", default: 0, null: false
    t.date "streak_start_date"
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.integer "current_weeks", default: 0, null: false
    t.integer "longest_weeks", default: 0, null: false
    t.date "last_active_week"
    t.index ["user_id", "workspace_id"], name: "index_user_streaks_on_user_id_and_workspace_id", unique: true
    t.index ["user_id"], name: "index_user_streaks_on_user_id"
    t.index ["workspace_id"], name: "index_user_streaks_on_workspace_id"
  end

  create_table "users", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "ai_instructions"
    t.datetime "confirmation_sent_at"
    t.string "confirmation_token"
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.datetime "current_sign_in_at"
    t.string "current_sign_in_ip"
    t.datetime "disabled_at"
    t.string "display_name"
    t.citext "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "job_title"
    t.datetime "last_sign_in_at"
    t.string "last_sign_in_ip"
    t.string "photo_url"
    t.uuid "referred_by_id"
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.integer "sign_in_count", default: 0, null: false
    t.boolean "superadmin", default: false, null: false
    t.string "uid"
    t.citext "unconfirmed_email"
    t.datetime "updated_at", null: false
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["disabled_at"], name: "index_users_on_disabled_at", where: "(disabled_at IS NOT NULL)"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["referred_by_id"], name: "index_users_on_referred_by_id"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["superadmin"], name: "index_users_on_superadmin", where: "(superadmin = true)"
    t.index ["uid"], name: "index_users_on_uid", unique: true, where: "(uid IS NOT NULL)"
  end

  create_table "visitor_sessions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "company"
    t.datetime "created_at", null: false
    t.string "email"
    t.datetime "enriched_at"
    t.jsonb "enrichment_data", default: {}
    t.string "enrichment_provider"
    t.datetime "first_seen_at"
    t.string "job_title"
    t.datetime "last_seen_at"
    t.string "linkedin_url"
    t.integer "page_view_count", default: 0, null: false
    t.string "referrer_source"
    t.datetime "updated_at", null: false
    t.string "visitor_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["email"], name: "index_visitor_sessions_on_email", where: "(email IS NOT NULL)"
    t.index ["workspace_id", "last_seen_at"], name: "index_visitor_sessions_on_workspace_id_and_last_seen_at"
    t.index ["workspace_id", "referrer_source"], name: "index_visitor_sessions_on_workspace_id_and_referrer_source"
    t.index ["workspace_id", "visitor_id"], name: "index_visitor_sessions_on_workspace_id_and_visitor_id", unique: true
    t.index ["workspace_id"], name: "index_visitor_sessions_on_workspace_id"
  end

  create_table "webhook_deliveries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "webhook_endpoint_id", null: false
    t.string "event", null: false
    t.jsonb "payload", default: {}, null: false
    t.uuid "request_id", null: false
    t.integer "attempts", default: 0, null: false
    t.integer "last_status_code"
    t.datetime "delivered_at"
    t.datetime "next_attempt_at"
    t.string "error_class"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["request_id"], name: "index_webhook_deliveries_on_request_id", unique: true
    t.index ["webhook_endpoint_id", "created_at"], name: "index_webhook_deliveries_on_webhook_endpoint_id_and_created_at"
    t.index ["webhook_endpoint_id"], name: "index_webhook_deliveries_on_webhook_endpoint_id"
  end

  create_table "webhook_endpoints", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "workspace_id", null: false
    t.string "url", null: false
    t.text "encrypted_secret"
    t.string "encrypted_secret_iv"
    t.string "events", default: [], null: false, array: true
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id"], name: "index_webhook_endpoints_on_workspace_id"
  end

  create_table "workspace_invitations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "accepted_at"
    t.datetime "created_at", null: false
    t.citext "email", null: false
    t.datetime "expires_at", null: false
    t.uuid "invited_by_id"
    t.integer "role", default: 0, null: false
    t.uuid "team_ids", default: [], null: false, array: true
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.uuid "workspace_id", null: false
    t.index ["invited_by_id"], name: "index_workspace_invitations_on_invited_by_id"
    t.index ["token"], name: "index_workspace_invitations_on_token", unique: true
    t.index ["workspace_id", "email"], name: "index_workspace_invitations_on_workspace_id_and_email"
    t.index ["workspace_id"], name: "index_workspace_invitations_on_workspace_id"
  end

  create_table "workspace_memberships", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.jsonb "agent_settings", default: {}, null: false
    t.datetime "created_at", null: false
    t.uuid "invited_by_id"
    t.datetime "joined_at"
    t.integer "role", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.jsonb "ui_preferences", default: {}, null: false
    t.index ["invited_by_id"], name: "index_workspace_memberships_on_invited_by_id"
    t.index ["role"], name: "index_workspace_memberships_on_role"
    t.index ["status"], name: "index_workspace_memberships_on_status"
    t.index ["user_id", "workspace_id"], name: "index_workspace_memberships_on_user_id_and_workspace_id", unique: true
    t.index ["user_id"], name: "index_workspace_memberships_on_user_id"
    t.index ["workspace_id"], name: "index_workspace_memberships_on_workspace_id"
  end

  create_table "workspace_subscriptions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "cancel_at_period_end", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "current_period_end"
    t.datetime "current_period_start"
    t.boolean "manual_override", default: false, null: false
    t.integer "price_per_user_cents", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.string "stripe_customer_id"
    t.string "stripe_subscription_id"
    t.uuid "subscription_plan_id", null: false
    t.datetime "trial_ends_at"
    t.datetime "updated_at", null: false
    t.string "billing_type", default: "stripe", null: false
    t.integer "user_count", default: 0, null: false
    t.uuid "workspace_id", null: false
    t.string "billing_interval"
    t.index ["billing_type"], name: "index_workspace_subscriptions_on_billing_type"
    t.index ["status"], name: "index_workspace_subscriptions_on_status"
    t.index ["stripe_customer_id"], name: "index_workspace_subscriptions_on_stripe_customer_id", unique: true, where: "(stripe_customer_id IS NOT NULL)"
    t.index ["stripe_subscription_id"], name: "index_workspace_subscriptions_on_stripe_subscription_id", unique: true, where: "(stripe_subscription_id IS NOT NULL)"
    t.index ["subscription_plan_id"], name: "index_workspace_subscriptions_on_subscription_plan_id"
    t.index ["workspace_id"], name: "index_workspace_subscriptions_on_workspace_id", unique: true
  end

  create_table "workspaces", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "company_size"
    t.datetime "created_at", null: false
    t.text "description"
    t.string "domain"
    t.boolean "domain_verified", default: false, null: false
    t.datetime "domain_verified_at"
    t.integer "health_score"
    t.string "industry"
    t.string "logo_url"
    t.string "name", null: false
    t.uuid "owner_id", null: false
    t.jsonb "settings", default: {}, null: false
    t.citext "slug", null: false
    t.datetime "suspended_at"
    t.uuid "suspended_by"
    t.string "suspension_reason"
    t.datetime "updated_at", null: false
    t.datetime "points_started_at", default: -> { "timezone('utc'::text, now())" }, null: false
    t.string "time_zone", default: "UTC", null: false
    t.index ["domain"], name: "index_workspaces_on_domain", unique: true, where: "(domain IS NOT NULL)"
    t.index ["owner_id"], name: "index_workspaces_on_owner_id"
    t.index ["slug"], name: "index_workspaces_on_slug", unique: true
    t.index ["suspended_at"], name: "index_workspaces_on_suspended_at", where: "(suspended_at IS NOT NULL)"
  end

  create_table "writing_samples", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.string "platform"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.uuid "workspace_id", null: false
    t.index ["user_id", "workspace_id"], name: "index_writing_samples_on_user_id_and_workspace_id"
  end

  add_foreign_key "calendar_events", "drafts", on_delete: :nullify
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "admin_audit_logs", "users", column: "admin_id"
  add_foreign_key "agent_oauth_codes", "agent_oauth_clients", on_delete: :cascade
  add_foreign_key "agent_oauth_codes", "users", on_delete: :cascade
  add_foreign_key "agent_oauth_tokens", "agent_oauth_clients", on_delete: :cascade
  add_foreign_key "agent_oauth_tokens", "users", on_delete: :cascade
  add_foreign_key "agent_runs", "agent_runs", column: "parent_run_id"
  add_foreign_key "agent_runs", "users"
  add_foreign_key "agent_runs", "workspaces"
  add_foreign_key "ai_conversations", "users"
  add_foreign_key "ai_conversations", "workspaces"
  add_foreign_key "ai_messages", "ai_conversations"
  add_foreign_key "ai_usage_logs", "users"
  add_foreign_key "ai_usage_logs", "workspaces"
  add_foreign_key "amplification_actions", "amplification_posts", on_delete: :cascade
  add_foreign_key "amplification_actions", "social_accounts", on_delete: :nullify
  add_foreign_key "amplification_actions", "users", on_delete: :cascade
  add_foreign_key "amplification_actions", "workspaces", on_delete: :cascade
  add_foreign_key "amplification_participants", "amplification_posts"
  add_foreign_key "amplification_participants", "users"
  add_foreign_key "amplification_posts", "users", column: "submitted_by_id"
  add_foreign_key "amplification_posts", "workspaces"
  add_foreign_key "api_keys", "workspaces", column: "newsletter_workspace_id", on_delete: :cascade
  add_foreign_key "api_keys", "users"
  add_foreign_key "assets", "assets", column: "rendition_of_id", on_delete: :nullify
  add_foreign_key "assets", "users", column: "uploaded_by_id"
  add_foreign_key "assets", "workspaces"
  add_foreign_key "automation_runs", "automations", on_delete: :cascade
  add_foreign_key "automation_runs", "drafts", on_delete: :nullify
  add_foreign_key "automation_runs", "feed_items", on_delete: :nullify
  add_foreign_key "automation_runs", "rss_feed_items", on_delete: :nullify
  add_foreign_key "automation_runs", "studio_renders", on_delete: :nullify
  add_foreign_key "automation_runs", "workspaces"
  add_foreign_key "automations", "campaigns", on_delete: :nullify
  add_foreign_key "automations", "rss_feeds", on_delete: :nullify
  add_foreign_key "automations", "studio_templates", on_delete: :nullify
  add_foreign_key "automations", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "automations", "workspaces"
  add_foreign_key "billing_events", "workspaces"
  add_foreign_key "bio_items", "assets", column: "thumbnail_asset_id", on_delete: :nullify
  add_foreign_key "bio_items", "bio_pages", on_delete: :cascade
  add_foreign_key "bio_items", "workspaces"
  add_foreign_key "bio_page_reports", "bio_pages", on_delete: :cascade
  add_foreign_key "bio_page_views", "bio_pages", on_delete: :cascade
  add_foreign_key "bio_page_views", "workspaces"
  add_foreign_key "bio_pages", "assets", column: "avatar_asset_id", on_delete: :nullify
  add_foreign_key "bio_pages", "short_link_domains", on_delete: :nullify
  add_foreign_key "bio_pages", "workspace_memberships", on_delete: :cascade
  add_foreign_key "bio_pages", "workspaces"
  add_foreign_key "bio_signups", "bio_pages", on_delete: :cascade
  add_foreign_key "bio_signups", "workspaces"
  add_foreign_key "brand_fonts", "users", column: "uploaded_by_id"
  add_foreign_key "brand_fonts", "workspaces"
  add_foreign_key "calendar_events", "assets", column: "media_asset_id", on_delete: :nullify
  add_foreign_key "calendar_events", "campaigns"
  add_foreign_key "calendar_events", "integrations"
  add_foreign_key "calendar_events", "recurrence_series"
  add_foreign_key "calendar_events", "slack_amplifications", on_delete: :nullify
  add_foreign_key "calendar_events", "social_accounts", on_delete: :nullify
  add_foreign_key "calendar_events", "users"
  add_foreign_key "calendar_events", "users", column: "assigned_to_id"
  add_foreign_key "calendar_events", "workspaces"
  add_foreign_key "campaign_assignments", "campaigns"
  add_foreign_key "campaign_assignments", "users"
  add_foreign_key "campaign_icps", "campaigns"
  add_foreign_key "campaign_icps", "icps"
  add_foreign_key "campaign_industries", "campaigns"
  add_foreign_key "campaign_industries", "industries"
  add_foreign_key "campaign_products", "campaigns"
  add_foreign_key "campaign_products", "products"
  add_foreign_key "campaign_rss_feeds", "campaigns"
  add_foreign_key "campaign_rss_feeds", "rss_feeds"
  add_foreign_key "campaign_teams", "campaigns"
  add_foreign_key "campaign_teams", "teams"
  add_foreign_key "campaigns", "users", column: "created_by_id"
  add_foreign_key "campaigns", "workspaces"
  add_foreign_key "checklist_items", "users"
  add_foreign_key "checklist_items", "workspaces"
  add_foreign_key "comment_campaign_contacts", "comment_campaigns", on_delete: :cascade
  add_foreign_key "comment_campaign_contacts", "social_accounts", on_delete: :nullify
  add_foreign_key "comment_campaigns", "social_accounts", on_delete: :nullify
  add_foreign_key "comment_campaigns", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "comment_campaigns", "workspaces", on_delete: :cascade
  add_foreign_key "company_conversations", "company_mailboxes", on_delete: :cascade
  add_foreign_key "company_mailboxes", "social_accounts", on_delete: :cascade
  add_foreign_key "company_mailboxes", "workspaces", on_delete: :cascade
  add_foreign_key "company_messages", "company_conversations", on_delete: :cascade
  add_foreign_key "compose_prompts", "campaigns"
  add_foreign_key "compose_prompts", "users", column: "created_by_id"
  add_foreign_key "compose_prompts", "workspaces"
  add_foreign_key "context_entries", "agent_runs", on_delete: :nullify
  add_foreign_key "context_entries", "context_entries", column: "supersedes_id", on_delete: :nullify
  add_foreign_key "context_entries", "users", column: "approved_by_id"
  add_foreign_key "context_entries", "users", column: "author_id"
  add_foreign_key "context_entries", "users", column: "created_by_id"
  add_foreign_key "context_entries", "workspaces"
  add_foreign_key "context_entry_events", "agent_runs", on_delete: :nullify
  add_foreign_key "context_entry_events", "context_entries", on_delete: :cascade
  add_foreign_key "context_entry_events", "workspaces"
  add_foreign_key "domain_verifications", "workspaces"
  add_foreign_key "drafts", "agent_runs", on_delete: :nullify
  add_foreign_key "drafts", "assets", column: "media_asset_id", on_delete: :nullify
  add_foreign_key "drafts", "automation_runs", on_delete: :nullify
  add_foreign_key "drafts", "campaigns"
  add_foreign_key "drafts", "users"
  add_foreign_key "drafts", "users", column: "approved_by_id", on_delete: :nullify
  add_foreign_key "drafts", "workspaces"
  add_foreign_key "email_confirmation_tokens", "users"
  add_foreign_key "extension_analytics_snapshots", "extension_tokens"
  add_foreign_key "extension_analytics_snapshots", "users"
  add_foreign_key "extension_analytics_snapshots", "workspaces"
  add_foreign_key "extension_tokens", "users"
  add_foreign_key "extension_tokens", "workspaces"
  add_foreign_key "feature_flag_overrides", "workspaces"
  add_foreign_key "feature_usages", "users"
  add_foreign_key "feature_usages", "workspaces"
  add_foreign_key "feed_items", "users", column: "approved_by_id", on_delete: :nullify
  add_foreign_key "feed_items", "users", column: "dismissed_by_id", on_delete: :nullify
  add_foreign_key "feed_items", "users", column: "pinned_by_id", on_delete: :nullify
  add_foreign_key "feed_items", "users", column: "submitted_by_id", on_delete: :nullify
  add_foreign_key "feed_items", "workspaces"
  add_foreign_key "figma_connections", "users", on_delete: :cascade
  add_foreign_key "figma_connections", "workspaces", on_delete: :cascade
  add_foreign_key "follower_snapshots", "integrations"
  add_foreign_key "follower_snapshots", "workspaces"
  add_foreign_key "goals", "users", on_delete: :cascade
  add_foreign_key "goals", "workspaces", on_delete: :cascade
  add_foreign_key "icps", "users", column: "created_by_id"
  add_foreign_key "icps", "workspaces"
  add_foreign_key "incentive_rewards", "workspaces"
  add_foreign_key "industries", "users", column: "created_by_id"
  add_foreign_key "industries", "workspaces"
  add_foreign_key "integrations", "users"
  add_foreign_key "integrations", "workspaces"
  add_foreign_key "invoices", "workspaces"
  add_foreign_key "mention_profiles", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "mention_profiles", "workspaces"
  add_foreign_key "notification_preferences", "users"
  add_foreign_key "notification_preferences", "workspaces"
  add_foreign_key "notifications", "users"
  add_foreign_key "notifications", "workspaces"
  add_foreign_key "oauth_tokens", "users"
  add_foreign_key "onboarding_states", "users"
  add_foreign_key "onboarding_states", "workspaces"
  add_foreign_key "page_views", "workspaces"
  add_foreign_key "pixel_configs", "workspaces"
  add_foreign_key "point_entries", "users", on_delete: :cascade
  add_foreign_key "point_entries", "workspaces", on_delete: :cascade
  add_foreign_key "point_redemptions", "incentive_rewards"
  add_foreign_key "point_redemptions", "users"
  add_foreign_key "point_redemptions", "users", column: "approved_by_id"
  add_foreign_key "point_redemptions", "workspaces"
  add_foreign_key "post_preview_links", "calendar_events", on_delete: :cascade
  add_foreign_key "post_preview_links", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "post_preview_links", "workspaces", on_delete: :cascade
  add_foreign_key "posting_windows", "teams", on_delete: :nullify
  add_foreign_key "posting_windows", "workspaces"
  add_foreign_key "product_memberships", "products"
  add_foreign_key "product_memberships", "users"
  add_foreign_key "products", "users", column: "created_by_id"
  add_foreign_key "products", "workspaces"
  add_foreign_key "prompt_evals", "users", column: "accepted_by_id", on_delete: :nullify
  add_foreign_key "prompt_evals", "users", column: "started_by_id", on_delete: :nullify
  add_foreign_key "recurrence_series", "workspaces"
  add_foreign_key "referrals", "users", column: "referred_user_id"
  add_foreign_key "referrals", "users", column: "referrer_id"
  add_foreign_key "rss_feed_items", "assets"
  add_foreign_key "rss_feed_items", "rss_feeds"
  add_foreign_key "rss_feed_items", "workspaces"
  add_foreign_key "rss_feeds", "users", column: "creator_id"
  add_foreign_key "rss_feeds", "workspaces"
  add_foreign_key "scheduled_engagements", "calendar_events", on_delete: :cascade
  add_foreign_key "scheduled_engagements", "social_accounts", column: "actor_id", on_delete: :nullify
  add_foreign_key "short_link_clicks", "short_links", on_delete: :cascade
  add_foreign_key "short_link_clicks", "workspaces"
  add_foreign_key "short_link_domains", "workspaces"
  add_foreign_key "short_links", "bio_items", on_delete: :nullify
  add_foreign_key "short_links", "calendar_events", on_delete: :nullify
  add_foreign_key "short_links", "short_link_domains"
  add_foreign_key "short_links", "workspaces"
  add_foreign_key "slack_amplifications", "users", on_delete: :cascade
  add_foreign_key "slack_amplifications", "workspaces", on_delete: :cascade
  add_foreign_key "slack_channel_links", "workspaces", on_delete: :cascade
  add_foreign_key "social_accounts", "integrations", on_delete: :cascade
  add_foreign_key "social_accounts", "users"
  add_foreign_key "social_accounts", "workspaces"
  add_foreign_key "studio_renders", "assets", on_delete: :cascade
  add_foreign_key "studio_renders", "rss_feed_items", on_delete: :nullify
  add_foreign_key "studio_renders", "studio_templates", on_delete: :cascade
  add_foreign_key "studio_renders", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "studio_templates", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "studio_templates", "workspaces", on_delete: :cascade
  add_foreign_key "support_ticket_messages", "support_tickets"
  add_foreign_key "support_ticket_messages", "users"
  add_foreign_key "support_tickets", "users"
  add_foreign_key "support_tickets", "workspaces"
  add_foreign_key "team_memberships", "teams"
  add_foreign_key "team_memberships", "users"
  add_foreign_key "teams", "users", column: "created_by_id"
  add_foreign_key "teams", "workspaces"
  add_foreign_key "tracked_profiles", "campaigns"
  add_foreign_key "tracked_profiles", "users"
  add_foreign_key "tracked_profiles", "users", column: "added_by_id"
  add_foreign_key "tracked_profiles", "workspaces"
  add_foreign_key "usage_quotas", "subscription_plans"
  add_foreign_key "usage_quotas", "workspaces"
  add_foreign_key "user_achievements", "users"
  add_foreign_key "user_achievements", "workspaces"
  add_foreign_key "user_point_balances", "users"
  add_foreign_key "user_point_balances", "workspaces"
  add_foreign_key "user_streaks", "users"
  add_foreign_key "user_streaks", "workspaces"
  add_foreign_key "users", "users", column: "referred_by_id", on_delete: :nullify
  add_foreign_key "visitor_sessions", "workspaces"
  add_foreign_key "webhook_deliveries", "webhook_endpoints", on_delete: :cascade
  add_foreign_key "webhook_endpoints", "workspaces", on_delete: :cascade
  add_foreign_key "workspace_invitations", "users", column: "invited_by_id"
  add_foreign_key "workspace_invitations", "workspaces"
  add_foreign_key "workspace_memberships", "users"
  add_foreign_key "workspace_memberships", "users", column: "invited_by_id", on_delete: :nullify
  add_foreign_key "workspace_memberships", "workspaces"
  add_foreign_key "workspace_subscriptions", "subscription_plans"
  add_foreign_key "workspace_subscriptions", "workspaces"
  add_foreign_key "workspaces", "users", column: "owner_id"
  add_foreign_key "writing_samples", "users"
  add_foreign_key "writing_samples", "workspaces"
end
