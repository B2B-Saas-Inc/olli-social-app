# frozen_string_literal: true

class CreateSlackAmplifications < ActiveRecord::Migration[8.1]
  def change
    create_table :slack_amplifications, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :team_id, null: false
      t.string :channel_id, null: false
      t.text :message, null: false
      t.string :status, null: false, default: "pending", index: true
      t.timestamps
    end
    add_reference :calendar_events, :slack_amplification, type: :uuid, foreign_key: { on_delete: :nullify }
    add_column :amplification_posts, :live_links, :jsonb, null: false, default: []
  end
end
