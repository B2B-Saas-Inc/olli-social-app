# frozen_string_literal: true

class AddFieldsToAmplificationPosts < ActiveRecord::Migration[7.2]
  def change
    add_column :amplification_posts, :content_preview, :text
    add_column :amplification_posts, :target_audience, :string
    add_column :amplification_posts, :post_url, :string
    add_column :amplification_posts, :submitted_by_id, :uuid

    add_index :amplification_posts, :submitted_by_id
    add_foreign_key :amplification_posts, :users, column: :submitted_by_id
  end
end
