# frozen_string_literal: true

# Whether each network gets the size of a merged video that fits it best (the
# default), or the size the draft names.
class AddFitMediaSizesToDrafts < ActiveRecord::Migration[8.0]
  def change
    add_column :drafts, :fit_media_sizes, :boolean, default: true, null: false, if_not_exists: true
  end
end
