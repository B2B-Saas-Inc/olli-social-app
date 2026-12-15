# frozen_string_literal: true

# People who leave their name and email on a Link in bio page. Guarded, so a
# schema that already has the table is left alone.
class CreateBioSignups < ActiveRecord::Migration[8.1]
  def up
    return if table_exists?(:bio_signups)

    create_table :bio_signups, id: :uuid do |t|
      t.references :bio_page, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :workspace, type: :uuid, null: false, foreign_key: true
      t.string :name, null: false
      t.citext :email, null: false
      t.string :webhook_status
      t.integer :webhook_attempts, null: false, default: 0
      t.datetime :webhook_delivered_at
      t.string :webhook_error
      t.timestamps
    end
    add_index :bio_signups, %i[bio_page_id email], unique: true
    add_index :bio_signups, %i[bio_page_id created_at]
  end

  def down
    drop_table :bio_signups if table_exists?(:bio_signups)
  end
end
