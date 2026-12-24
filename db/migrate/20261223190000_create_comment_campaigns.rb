# frozen_string_literal: true

class CreateCommentCampaigns < ActiveRecord::Migration[8.1]
  def change
    create_table :comment_campaigns, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :social_account, type: :uuid, foreign_key: { on_delete: :nullify }
      t.references :created_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :name, null: false
      t.boolean :enabled, null: false, default: false
      t.datetime :enabled_at
      t.string :post_external_id, :post_title, :post_url
      t.string :keywords, array: true, null: false, default: []
      t.string :match_mode, null: false, default: "contains"
      t.string :asks, array: true, null: false, default: []
      t.boolean :wait_for_reply, null: false, default: false
      t.text :opening_message, :follow_message, :message, :public_reply
      t.string :link_url
      t.timestamps
    end

    create_table :comment_campaign_contacts, id: :uuid do |t|
      t.references :comment_campaign, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :social_account, type: :uuid, index: false, foreign_key: { on_delete: :nullify }
      t.string :comment_id, :author_key, null: false
      t.string :name, :person_id, :last_message_id, :error
      t.string :status, null: false, default: "pending"
      t.boolean :followed # rubocop:disable Rails/ThreeStateBooleanColumn -- null: Meta has not said
      t.datetime :commented_at, null: false
      t.datetime :replied_at, :delivered_at
      t.timestamps
      t.index %i[comment_campaign_id author_key], unique: true, name: "index_comment_contacts_on_campaign_and_author"
      t.index %i[social_account_id comment_id], unique: true, name: "index_comment_contacts_on_account_and_comment"
      t.index %i[social_account_id person_id], name: "index_comment_contacts_on_account_and_person"
      t.index %i[status updated_at], name: "index_comment_contacts_on_status_and_updated_at"
    end
  end
end
