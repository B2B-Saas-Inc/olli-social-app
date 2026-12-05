class CreateScheduledEngagements < ActiveRecord::Migration[8.1]
  def change
    create_table :scheduled_engagements, id: :uuid do |t|
      t.references :calendar_event, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :actor, type: :uuid, foreign_key: { to_table: :social_accounts, on_delete: :nullify }
      t.string :actor_name, null: false
      t.string :kind, null: false
      t.text :body
      t.integer :delay_minutes, null: false
      t.string :status, null: false, default: "pending"
      t.timestamps
      t.index [:calendar_event_id, :actor_id, :kind], unique: true, name: "idx_engagement_once"
      t.index [:status, :updated_at]
    end
  end
end
