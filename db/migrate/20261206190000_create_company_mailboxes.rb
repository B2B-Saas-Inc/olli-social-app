# frozen_string_literal: true

class CreateCompanyMailboxes < ActiveRecord::Migration[8.0]
  def change
    create_table :company_mailboxes, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :social_account, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string :platform, :external_id, null: false
      t.uuid :readers, :responders, array: true, null: false, default: []
      t.jsonb :checkpoint, null: false, default: {}
      t.datetime :last_sync_at, :retry_at
      t.timestamps
      t.index [:platform, :external_id], unique: true
    end
    create_table :company_conversations, id: :uuid do |t|
      t.references :company_mailbox, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :external_id, :peer, null: false
      t.datetime :last_activity_at, null: false
      t.datetime :last_inbound_at
      t.jsonb :read_through, null: false, default: {}
      t.index [:company_mailbox_id, :external_id], unique: true
    end
    create_table :company_messages, id: :uuid do |t|
      t.references :company_conversation, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :external_id, :request_id
      t.uuid :author_id
      t.string :direction, :outcome, null: false
      t.text :encrypted_body
      t.string :encrypted_body_iv
      t.datetime :occurred_at, null: false
      t.index [:company_conversation_id, :external_id], unique: true
      t.index [:company_conversation_id, :request_id], unique: true
    end
  end
end
