# frozen_string_literal: true

class AddSocialDeliveryState < ActiveRecord::Migration[8.0]
  def change
    change_table :calendar_events, bulk: true do |t|
      t.jsonb :publishing_state, null: false, default: {}
      t.text :publishing_alt_text
      t.jsonb :youtube_options, null: false, default: {}
    end
  end
end
