# frozen_string_literal: true

# The page's own description of its picture (og:image:alt), for the Feed card's
# alt text (spec 16). Guarded, because production's schema can differ from
# db/schema.rb.
class AddImageAltToFeedItems < ActiveRecord::Migration[8.1]
  def up
    add_column :feed_items, :image_alt, :string unless column_exists?(:feed_items, :image_alt)
  end

  def down
    remove_column :feed_items, :image_alt, if_exists: true
  end
end
