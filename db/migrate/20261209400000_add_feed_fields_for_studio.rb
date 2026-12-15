# frozen_string_literal: true

# Studio fills templates from RSS items: the item's author is kept for
# {{author}}, and an image made from an item remembers which one. Guarded so a
# database that already has the columns, for example after a schema load,
# migrates cleanly.
class AddFeedFieldsForStudio < ActiveRecord::Migration[8.1]
  def change
    add_column :rss_feed_items, :author, :string, if_not_exists: true
    add_reference :studio_renders, :rss_feed_item, type: :uuid, if_not_exists: true,
                                                   foreign_key: { on_delete: :nullify }, index: true
  end
end
