# frozen_string_literal: true

# Posts made on a connected account outside Olli are imported so their numbers
# can be read. imported_at marks them; posts made in Olli leave it empty. The
# unique index keeps two imports running at once from adding the same post
# twice. Production's schema has drifted from db/schema.rb before, so each step
# checks first.
class AddImportedAtToCalendarEvents < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  INDEX = "index_calendar_events_on_imported_post"

  def up
    add_column :calendar_events, :imported_at, :datetime, if_not_exists: true
    add_index :calendar_events, %i[workspace_id platform external_post_id], unique: true, name: INDEX,
                                                                            where: "imported_at IS NOT NULL",
                                                                            algorithm: :concurrently, if_not_exists: true
  end

  def down
    remove_index :calendar_events, name: INDEX, algorithm: :concurrently, if_exists: true
    remove_column :calendar_events, :imported_at, if_exists: true
  end
end
