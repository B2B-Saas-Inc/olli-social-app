# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261209310000_clear_stub_enrichment_from_visitor_sessions")

# The stub behind the Enrich button marked visitors enriched without adding anything.
RSpec.describe ClearStubEnrichmentFromVisitorSessions do
  let(:workspace) { create(:workspace) }

  def visitor(attributes = {})
    VisitorSession.create!({ workspace: workspace, visitor_id: SecureRandom.uuid }.merge(attributes))
  end

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
  end

  it "clears enriched_at that the stub set and keeps the visitor's data" do
    stubbed = visitor(company: "Analytical Engines", email: "ada@example.com", enriched_at: 1.day.ago)

    migrate(:up)

    stubbed.reload
    expect(stubbed).not_to be_enriched
    expect(stubbed.company).to eq("Analytical Engines")
    expect(stubbed.email).to eq("ada@example.com")
  end

  it "keeps enrichments a provider made" do
    enriched_at = 1.day.ago.change(usec: 0)
    real = visitor(company: "Difference Ltd", enriched_at: enriched_at, enrichment_provider: "vector")

    migrate(:up)

    expect(real.reload.enriched_at).to eq(enriched_at)
  end

  it "leaves unenriched visitors alone" do
    plain = visitor

    expect { migrate(:up) }.not_to(change { plain.reload.updated_at })
  end
end
