# frozen_string_literal: true

# Automations (spec 7, 11.4, 11.5): an RSS item or a signed webhook becomes a
# Studio image and a post, scheduled or held for approval. Guarded, because
# production's schema can differ from db/schema.rb.
class CreateAutomations < ActiveRecord::Migration[8.1]
  def up
    create_automations unless table_exists?(:automations)
    create_runs unless table_exists?(:automation_runs)
    add_draft_approval
  end

  def down
    remove_column :drafts, :automation_run_id, if_exists: true
    remove_column :drafts, :approval_state, if_exists: true
    drop_table :automation_runs, if_exists: true
    drop_table :automations, if_exists: true
  end

  private

  def create_automations
    create_table :automations, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: true
      t.references :created_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.string :name, null: false
      t.boolean :enabled, null: false, default: false
      t.string :trigger_type, null: false
      t.references :rss_feed, type: :uuid, foreign_key: { on_delete: :nullify }
      t.string :webhook_token
      # The signing secret, encrypted like other tokens (HMAC needs the secret
      # itself, so a digest cannot check a signature).
      t.text :encrypted_webhook_secret
      t.string :encrypted_webhook_secret_iv
      t.jsonb :field_map, null: false, default: {}
      t.references :studio_template, type: :uuid, foreign_key: { on_delete: :nullify }, index: false
      t.references :campaign, type: :uuid, foreign_key: { on_delete: :nullify }, index: false
      t.string :prompt_mode, null: false, default: "rotate"
      t.integer :prompt_cursor, null: false, default: 0
      t.uuid :social_account_ids, array: true, null: false, default: []
      t.string :schedule_mode, null: false, default: "next_open_slot"
      t.boolean :hold_for_approval, null: false, default: false
      t.integer :consecutive_failures, null: false, default: 0
      t.datetime :enabled_at
      t.datetime :last_run_at
      t.timestamps
    end
    add_index :automations, :webhook_token, unique: true, where: "webhook_token IS NOT NULL"
  end

  def create_runs
    create_table :automation_runs, id: :uuid do |t|
      t.references :automation, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :workspace, type: :uuid, null: false, foreign_key: true
      t.boolean :test, null: false, default: false
      t.string :status, null: false, default: "running"
      t.references :rss_feed_item, type: :uuid, foreign_key: { on_delete: :nullify }, index: false
      t.references :feed_item, type: :uuid, foreign_key: { on_delete: :nullify }
      t.jsonb :payload, null: false, default: {}
      t.string :idempotency_key
      t.references :studio_render, type: :uuid, foreign_key: { on_delete: :nullify }, index: false
      t.references :draft, type: :uuid, foreign_key: { on_delete: :nullify }, index: false
      t.uuid :calendar_event_ids, array: true, null: false, default: []
      t.datetime :scheduled_for
      t.integer :failed_step
      t.text :error
      t.string :title
      t.datetime :finished_at
      t.timestamps
    end
    add_index :automation_runs, %i[automation_id created_at]
    # One run per item per automation (spec 7.4); tests may repeat.
    add_index :automation_runs, %i[automation_id rss_feed_item_id], unique: true,
                                                                    where: "rss_feed_item_id IS NOT NULL AND test = false",
                                                                    name: "index_automation_runs_one_per_item"
    add_index :automation_runs, %i[automation_id idempotency_key], where: "idempotency_key IS NOT NULL"
  end

  def add_draft_approval
    add_column :drafts, :approval_state, :string, null: false, default: "none" unless column_exists?(:drafts, :approval_state)
    return if column_exists?(:drafts, :automation_run_id)

    add_reference :drafts, :automation_run, type: :uuid, foreign_key: { on_delete: :nullify }, index: true
  end
end
