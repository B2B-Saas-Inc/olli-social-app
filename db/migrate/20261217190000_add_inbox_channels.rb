# frozen_string_literal: true

# A mailbox now reads up to two channels: private messages and public comments
# on the account's own posts. A conversation records which one it came from,
# and a comment thread keeps the post it sits under. Names and profile
# pictures are kept where the network shares them.
class AddInboxChannels < ActiveRecord::Migration[8.1]
  def up
    add_column :company_conversations, :kind, :string, null: false, default: "messages", if_not_exists: true
    add_column :company_conversations, :title, :string, if_not_exists: true
    add_column :company_conversations, :url, :string, if_not_exists: true
    add_column :company_conversations, :name, :string, if_not_exists: true
    add_column :company_conversations, :avatar, :string, if_not_exists: true
    add_column :company_messages, :sender, :string, if_not_exists: true
    add_column :company_messages, :avatar, :string, if_not_exists: true

    execute <<~SQL.squish
      UPDATE company_conversations SET kind = 'comments'
      FROM company_mailboxes
      WHERE company_mailboxes.id = company_conversations.company_mailbox_id
        AND company_mailboxes.platform IN ('threads', 'youtube')
    SQL
    # A checkpoint now names its channel. An old one restarts from the top;
    # imports merge by provider ID, so nothing is duplicated.
    execute "UPDATE company_mailboxes SET checkpoint = '{}'"
  end

  def down
    remove_column :company_messages, :avatar, if_exists: true
    remove_column :company_messages, :sender, if_exists: true
    remove_column :company_conversations, :avatar, if_exists: true
    remove_column :company_conversations, :name, if_exists: true
    remove_column :company_conversations, :url, if_exists: true
    remove_column :company_conversations, :title, if_exists: true
    remove_column :company_conversations, :kind, if_exists: true
  end
end
