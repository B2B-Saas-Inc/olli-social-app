# frozen_string_literal: true

class CreateComposePrompts < ActiveRecord::Migration[8.1]
  def change
    # Drop and recreate if table exists with wrong PK type (bigint instead of uuid)
    if table_exists?(:compose_prompts)
      pk_type = connection.select_value("SELECT data_type FROM information_schema.columns WHERE table_name = 'compose_prompts' AND column_name = 'id'")
      drop_table :compose_prompts if pk_type != 'uuid'
    end

    unless table_exists?(:compose_prompts)
      create_table :compose_prompts, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :workspace, type: :uuid, foreign_key: true
        t.references :campaign, type: :uuid, foreign_key: true
        t.references :created_by, type: :uuid, foreign_key: { to_table: :users }
        t.string :title, null: false
        t.string :category, null: false, default: "custom"
        t.text :body, null: false
        t.text :instructions
        t.text :variables, array: true, default: []
        t.boolean :is_system, default: false, null: false
        t.integer :position, default: 0, null: false
        t.timestamps
      end
    end

    unless index_exists?(:compose_prompts, [:is_system, :position])
      add_index :compose_prompts, [:is_system, :position]
    end
  end
end
