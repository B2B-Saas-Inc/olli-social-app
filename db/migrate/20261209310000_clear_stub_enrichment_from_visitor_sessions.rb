# frozen_string_literal: true

# The Enrich button used to run a stub that copied a visitor's existing fields
# back and set enriched_at, so visitors showed as "Enriched" with nothing added.
# A real enrichment (the provider webhook) always records enrichment_provider,
# so an enriched_at without one came from the stub.
class ClearStubEnrichmentFromVisitorSessions < ActiveRecord::Migration[8.1]
  def up
    # Production's schema has differed from db/schema.rb before.
    return unless column_exists?(:visitor_sessions, :enriched_at) &&
                  column_exists?(:visitor_sessions, :enrichment_provider)

    execute(<<~SQL.squish)
      UPDATE visitor_sessions
      SET enriched_at = NULL, updated_at = NOW()
      WHERE enriched_at IS NOT NULL AND enrichment_provider IS NULL
    SQL
  end

  # The cleared timestamps recorded an enrichment that never happened, so
  # there is nothing worth restoring.
  def down; end
end
