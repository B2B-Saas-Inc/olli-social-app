# frozen_string_literal: true

class AddMissingColumnsToAmplificationPosts < ActiveRecord::Migration[8.1]
  def change
    add_reference :amplification_posts, :submitted_by, null: false, foreign_key: { to_table: :users }, type: :uuid
    add_column :amplification_posts, :content_preview, :text
    add_column :amplification_posts, :target_audience, :string
    add_column :amplification_posts, :post_url, :string
  end
end
