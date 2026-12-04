# frozen_string_literal: true

# active_storage_attachments.record_id is uuid, but active_storage_variant_records
# was created with a bigint id. A variant record's image attachment therefore got
# a null record_id, and saving any tracked variant raised PG::NotNullViolation.
#
# The table should be empty, because the failed image save rolls the variant
# record back with it. Blobs, their foreign key and the unique index are untouched.
class ChangeActiveStorageVariantRecordsIdToUuid < ActiveRecord::Migration[8.1]
  def up
    # A row inserted some other way cannot have an image, since no uuid record_id
    # can point at a bigint id. Active Storage would still treat it as an already
    # processed variant, so drop it and let the variant be regenerated on demand.
    execute "DELETE FROM active_storage_variant_records"

    remove_column :active_storage_variant_records, :id
    add_column :active_storage_variant_records, :id, :uuid, primary_key: true, default: -> { "gen_random_uuid()" }
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
