# frozen_string_literal: true

# Lets the avatar recognise a retried turn instead of saving the prompt twice.
class AddClientTurnIdToAiMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :ai_messages, :client_turn_id, :string unless column_exists?(:ai_messages, :client_turn_id)

    return if index_exists?(:ai_messages, %i[ai_conversation_id client_turn_id])

    add_index :ai_messages, %i[ai_conversation_id client_turn_id],
              unique: true, where: "client_turn_id IS NOT NULL"
  end
end
