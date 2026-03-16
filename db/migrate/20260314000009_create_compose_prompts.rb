# frozen_string_literal: true

class CreateComposePrompts < ActiveRecord::Migration[8.1]
  def change
    create_table :compose_prompts, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.uuid :workspace_id
      t.uuid :campaign_id
      t.uuid :created_by_id
      t.string :title, null: false
      t.string :category, null: false, default: "custom"
      t.text :body, null: false
      t.text :instructions
      t.text :variables, array: true, default: []
      t.boolean :is_system, default: false, null: false
      t.integer :position, default: 0, null: false
      t.timestamps
    end

    add_index :compose_prompts, :workspace_id
    add_index :compose_prompts, :campaign_id
    add_index :compose_prompts, [:is_system, :position]
  end
end
