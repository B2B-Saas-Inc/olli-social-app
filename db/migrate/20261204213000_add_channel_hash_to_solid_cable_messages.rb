# frozen_string_literal: true

# Solid Cable 3 writes and polls messages by channel_hash. The table was created
# without it, so every broadcast failed.
class AddChannelHashToSolidCableMessages < ActiveRecord::Migration[8.0]
  def up
    # The default only fills rows already there: no channel hashes to 0, so none
    # of them is delivered, and Solid Cable trims them.
    add_column :solid_cable_messages, :channel_hash, :bigint, null: false, default: 0, if_not_exists: true
    change_column_default :solid_cable_messages, :channel_hash, nil
    add_index :solid_cable_messages, :channel_hash, if_not_exists: true
  end

  def down
    remove_column :solid_cable_messages, :channel_hash, if_exists: true
  end
end
