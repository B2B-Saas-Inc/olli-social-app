# frozen_string_literal: true

class CreateAiConversationsAndMessages < ActiveRecord::Migration[8.0]
  def change
    create_table :ai_conversations do |t|
      t.references :workspace, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :title
      t.string :status, default: "active"
      t.jsonb :metadata, default: {}
      t.timestamps
    end

    add_index :ai_conversations, [:workspace_id, :user_id]
    add_index :ai_conversations, :status

    create_table :ai_messages do |t|
      t.references :ai_conversation, null: false, foreign_key: true
      t.string :role, null: false
      t.text :content
      t.string :tool_name
      t.jsonb :tool_input
      t.jsonb :tool_result
      t.integer :input_tokens
      t.integer :output_tokens
      t.timestamps
    end

    add_index :ai_messages, :role
  end
end

