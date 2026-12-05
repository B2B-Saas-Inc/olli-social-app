# frozen_string_literal: true

# Per-network versions of a draft, and the reply posts of an X thread.
#
# Guarded because production's schema has differed from db/schema.rb before.
class AddPostVersionsAndThreads < ActiveRecord::Migration[8.1]
  def change
    add_column :drafts, :variants, :jsonb, default: {}, null: false, if_not_exists: true
    add_reference :drafts, :media_asset, type: :uuid, index: true, if_not_exists: true,
                                         foreign_key: { to_table: :assets, on_delete: :nullify }

    add_column :calendar_events, :thread_replies, :jsonb, default: [], null: false, if_not_exists: true
    add_column :calendar_events, :thread_post_ids, :jsonb, default: [], null: false, if_not_exists: true
  end
end
