# frozen_string_literal: true

# Flags are evaluated by PostHog; nothing reads these tables.
#
# Guarded because production's schema has differed from db/schema.rb before.
class DropFlipperTables < ActiveRecord::Migration[8.1]
  def up
    drop_table :flipper_gates, if_exists: true
    drop_table :flipper_features, if_exists: true
  end

  # Brings back the tables, not the rows.
  def down
    create_table :flipper_features, if_not_exists: true do |t|
      t.string :key, null: false
      t.timestamps
      t.index :key, unique: true
    end

    create_table :flipper_gates, if_not_exists: true do |t|
      t.string :feature_key, null: false
      t.string :key, null: false
      t.text :value
      t.timestamps
      t.index %i[feature_key key value], unique: true
    end
  end
end
