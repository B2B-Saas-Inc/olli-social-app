# frozen_string_literal: true

# A blob's preview_image attaches to the blob itself, and active_storage_blobs
# has a bigint id, so a uuid record_id was left null and raised
# PG::NotNullViolation. A string column holds both kinds of id.
#
# Blob ids stay as they are on purpose: they are encoded in the permanent signed
# ids behind every blob URL already handed out.
#
# The cost is that SQL joins from a uuid-keyed table to its attachments
# (joins, eager_load, where.missing) no longer work. Preloading (includes,
# with_attached_*) is unaffected.
class ChangeActiveStorageAttachmentsRecordIdToString < ActiveRecord::Migration[8.1]
  def up
    change_column :active_storage_attachments, :record_id, :string, using: "record_id::text"
  end

  # Fails and rolls back while any blob has a preview image, because that row's
  # record_id is not a uuid.
  def down
    change_column :active_storage_attachments, :record_id, :uuid, using: "record_id::uuid"
  end
end
