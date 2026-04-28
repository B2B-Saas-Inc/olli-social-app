# frozen_string_literal: true

class CreateRecurrenceSeries < ActiveRecord::Migration[8.1]
  def change
    create_table :recurrence_series, id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
      # index: true is the default for t.references — no separate add_index needed
      t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
      t.string  :frequency, null: false
      t.integer :interval,  null: false, default: 1
      t.string  :end_type,  null: false
      t.integer :occurrences
      t.date    :ends_on
      t.timestamps
    end
  end
end
