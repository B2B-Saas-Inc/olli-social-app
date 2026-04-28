# frozen_string_literal: true

class CreateAmplificationPosts < ActiveRecord::Migration[8.0]
def change
create_table :amplification_posts, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :original_post_id, null: false
t.string :platform, null: false
t.jsonb :metrics, default: {}, null: false

  t.timestamps null: false  
end

add_index :amplification_posts, [:workspace_id, :platform]  
add_index :amplification_posts, :original_post_id  
end
end

