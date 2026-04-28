# frozen_string_literal: true

class CreateSolidCableMessages < ActiveRecord::Migration[8.0]
  def change
    create_table :solid_cable_messages do |t|
      t.text :channel
      t.text :payload
      t.datetime :created_at, null: false
      t.index [:channel], name: "index_solid_cable_messages_on_channel"
      t.index [:created_at], name: "index_solid_cable_messages_on_created_at"
    end
  end
end
