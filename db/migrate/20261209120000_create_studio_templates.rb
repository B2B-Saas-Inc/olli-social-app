# frozen_string_literal: true

# Studio turns a screenshot of a post into a reusable layout (definition) and
# keeps a row for every image made from it. Guarded so a database that already
# has the tables, for example after a schema load, migrates cleanly.
class CreateStudioTemplates < ActiveRecord::Migration[8.1]
  def change
    create_table :studio_templates, id: :uuid, if_not_exists: true do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :name, null: false
      t.string :status, null: false, default: "extracting"
      t.jsonb :definition, null: false, default: {}
      # Where the creative sits in the screenshot, as fractions [x0, y0, x1, y1].
      t.jsonb :source_box
      t.integer :schema_version, null: false, default: 1
      t.boolean :use_brand_kit, null: false, default: false
      t.string :failure_reason
      t.string :ai_model
      t.integer :renders_count, null: false, default: 0
      t.datetime :last_used_at
      t.timestamps
      t.index %i[workspace_id created_at]
    end

    create_table :studio_renders, id: :uuid, if_not_exists: true do |t|
      t.references :studio_template, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :asset, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }
      t.jsonb :values, null: false, default: {}
      t.timestamps
      t.index %i[studio_template_id created_at]
    end
  end
end
