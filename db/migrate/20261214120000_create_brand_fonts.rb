# frozen_string_literal: true

# Fonts a workspace uploads for its brand kit, and the Google Fonts files Olli
# keeps so Link in bio pages and server-drawn images can use a Google font
# without the visitor's browser asking Google for it. Guarded, because
# production's schema can differ from db/schema.rb.
class CreateBrandFonts < ActiveRecord::Migration[8.1]
  def up
    unless table_exists?(:brand_fonts)
      create_table :brand_fonts, id: :uuid do |t|
        t.uuid :workspace_id, null: false
        t.uuid :uploaded_by_id
        t.string :family, null: false
        t.integer :weight, null: false, default: 400
        t.string :style, null: false, default: "normal"
        t.string :category, null: false, default: "sans-serif"
        t.string :file_format, null: false
        t.timestamps
      end
      add_index :brand_fonts, %i[workspace_id family]
      add_index :brand_fonts, :uploaded_by_id
      add_foreign_key :brand_fonts, :workspaces
      add_foreign_key :brand_fonts, :users, column: :uploaded_by_id
    end

    return if table_exists?(:google_font_files)

    create_table :google_font_files, id: :uuid do |t|
      t.string :family, null: false
      t.integer :weight, null: false
      t.string :style, null: false
      t.timestamps
    end
    add_index :google_font_files, %i[family weight style], unique: true
  end

  def down
    drop_table :google_font_files, if_exists: true
    drop_table :brand_fonts, if_exists: true
  end
end
