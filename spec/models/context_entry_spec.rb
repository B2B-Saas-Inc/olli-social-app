# frozen_string_literal: true

require "rails_helper"

RSpec.describe ContextEntry do
  let(:workspace) { create(:workspace) }

  def entry(**attributes)
    described_class.create!({ workspace: workspace, kind: "fact", body: "We serve 400 teams.", source_type: "user" }
                              .merge(attributes))
  end

  it "fingerprints the body regardless of case and spacing" do
    first = entry(body: "We serve  400 teams.")
    expect(first.fingerprint).to eq(described_class.fingerprint_for(kind: "fact", body: "we serve 400 TEAMS."))
  end

  it "counts only active, unexpired entries as live" do
    live = entry
    entry(status: "proposed", body: "Proposed.")
    entry(kind: "insight", body: "Old insight.", expires_at: 1.day.ago)
    expect(workspace.context_entries.live).to contain_exactly(live)
  end

  it "rejects an unknown kind" do
    expect { entry(kind: "gossip") }.to raise_error(ActiveRecord::RecordInvalid)
  end
end
