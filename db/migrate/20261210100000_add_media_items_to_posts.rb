# frozen_string_literal: true

# A post or draft can carry several images, in order: media_items holds
# [{ "asset_id" => uuid, "alt_text" => text }]. media_asset_id stays the first
# item's, so existing posts, videos and older clients keep working.
#
# Guarded: production's schema has differed from db/schema.rb before, so each
# step checks what is there. Safe to run again.
class AddMediaItemsToPosts < ActiveRecord::Migration[8.1]
  def up
    %i[calendar_events drafts].each do |table|
      next unless table_exists?(table)

      add_column table, :media_items, :jsonb, default: [], null: false unless column_exists?(table, :media_items)
    end
    backfill
  end

  def down
    %i[calendar_events drafts].each do |table|
      remove_column table, :media_items if table_exists?(table) && column_exists?(table, :media_items)
    end
  end

  private

  # Every post and draft that has a file gets it as its one item. A post's
  # image description comes with it.
  def backfill
    if column_exists?(:calendar_events, :media_items) && column_exists?(:calendar_events, :media_asset_id)
      alt = column_exists?(:calendar_events, :publishing_alt_text) ? "NULLIF(publishing_alt_text, '')" : "NULL"
      execute <<~SQL.squish
        UPDATE calendar_events
        SET media_items = jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('asset_id', media_asset_id, 'alt_text', #{alt})))
        WHERE media_asset_id IS NOT NULL AND media_items = '[]'::jsonb
      SQL
    end
    return unless column_exists?(:drafts, :media_items) && column_exists?(:drafts, :media_asset_id)

    execute <<~SQL.squish
      UPDATE drafts SET media_items = jsonb_build_array(jsonb_build_object('asset_id', media_asset_id))
      WHERE media_asset_id IS NOT NULL AND media_items = '[]'::jsonb
    SQL
  end
end
