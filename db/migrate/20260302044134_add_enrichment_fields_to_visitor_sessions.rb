# frozen_string_literal: true

class AddEnrichmentFieldsToVisitorSessions < ActiveRecord::Migration[8.1]
  def change
    add_column :visitor_sessions, :job_title, :string
    add_column :visitor_sessions, :enrichment_provider, :string
    add_column :visitor_sessions, :enrichment_data, :jsonb, default: {}
  end
end
