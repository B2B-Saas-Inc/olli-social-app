# frozen_string_literal: true

# Links added to a Link in bio page before it had a host to serve from were never
# given short links, so the page left them off. Gives them theirs. Guarded, and
# safe to run again.
class BackfillBioLinkShortLinks < ActiveRecord::Migration[8.1]
  def up
    return unless %i[bio_pages bio_items short_links].all? { |table| table_exists?(table) }
    return unless column_exists?(:short_links, :bio_item_id)

    BioPages::LinkSync.backfill
  end

  def down; end
end
