# frozen_string_literal: true

# A video can hold several sizes of the same content. Each extra size is an
# asset of its own whose rendition_of_id names the main one. Thumbnails (a
# video's first frame, an uploaded cover or a link's og:image) are attached
# files; these columns say where one came from and when it was last tried.
class AddRenditionsAndPreviewsToAssets < ActiveRecord::Migration[8.0]
  def change
    add_column :assets, :rendition_of_id, :uuid, if_not_exists: true
    add_index :assets, :rendition_of_id, if_not_exists: true
    add_foreign_key :assets, :assets, column: :rendition_of_id, on_delete: :nullify, if_not_exists: true
    add_column :assets, :thumbnail_kind, :string, if_not_exists: true
    add_column :assets, :preview_status, :string, if_not_exists: true
    add_column :assets, :preview_checked_at, :datetime, if_not_exists: true
  end
end
