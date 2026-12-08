# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261209000000_add_post_metrics_to_calendar_events")

# Production's schema can differ from db/schema.rb, so the migration must
# cope with the column being there already.
RSpec.describe AddPostMetricsToCalendarEvents do
  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
  end

  it "runs when the column already exists" do
    expect { migrate(:up) }.not_to raise_error
    expect(CalendarEvent.connection.column_exists?(:calendar_events, :post_metrics)).to be(true)
  end
end
