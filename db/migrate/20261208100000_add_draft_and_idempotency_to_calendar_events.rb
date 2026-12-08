# frozen_string_literal: true

class AddDraftAndIdempotencyToCalendarEvents < ActiveRecord::Migration[8.0]
  def change
    add_reference :calendar_events, :draft, type: :uuid, foreign_key: { on_delete: :nullify }, index: true
    add_column :calendar_events, :idempotency_key, :string, limit: 255
    add_index :calendar_events, %i[workspace_id idempotency_key],
              unique: true, where: "idempotency_key IS NOT NULL",
              name: "index_calendar_events_on_workspace_id_and_idempotency_key"
  end
end
