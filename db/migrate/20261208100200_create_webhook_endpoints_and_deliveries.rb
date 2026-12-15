# frozen_string_literal: true

class CreateWebhookEndpointsAndDeliveries < ActiveRecord::Migration[8.0]
  def change
    create_table :webhook_endpoints, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :url, null: false
      t.text :encrypted_secret
      t.string :encrypted_secret_iv
      t.string :events, array: true, null: false, default: []
      t.boolean :active, null: false, default: true
      t.timestamps
    end

    create_table :webhook_deliveries, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.references :webhook_endpoint, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :event, null: false
      t.jsonb :payload, null: false, default: {}
      t.uuid :request_id, null: false
      t.integer :attempts, null: false, default: 0
      t.integer :last_status_code
      t.datetime :delivered_at
      t.datetime :next_attempt_at
      t.string :error_class
      t.timestamps
    end
    add_index :webhook_deliveries, :request_id, unique: true
    add_index :webhook_deliveries, %i[webhook_endpoint_id created_at]
  end
end
