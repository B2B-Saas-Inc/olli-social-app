# frozen_string_literal: true

# Only events with a social_account_id are published automatically. Every row that
# exists when this runs has none, so nothing already on a calendar gets posted.
class AddSocialPublishingToCalendarEvents < ActiveRecord::Migration[8.0]
  def change
    add_reference :calendar_events, :social_account, type: :uuid, foreign_key: { on_delete: :nullify }
    add_reference :calendar_events, :media_asset, type: :uuid, foreign_key: { to_table: :assets, on_delete: :nullify }
    add_column :calendar_events, :external_post_id, :string
    add_column :calendar_events, :external_post_url, :string
    add_column :calendar_events, :publish_error, :text
    add_column :calendar_events, :publish_started_at, :datetime
    add_column :calendar_events, :published_at, :datetime

    add_index :calendar_events, %i[status scheduled_for],
              where: "social_account_id IS NOT NULL",
              name: "index_calendar_events_due_for_publishing"
  end
end
