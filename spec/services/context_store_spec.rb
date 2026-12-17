# frozen_string_literal: true

require "rails_helper"

RSpec.describe ContextStore do
  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:run) do
    AgentRun.create!(workspace: workspace, agent: "context_steward", trigger: "schedule", trace_id: "t", span_id: "s")
  end
  let(:clean) { ContextStore::Hygiene::Check.new(duplicate: nil, contradicts: nil) }

  before do
    allow(ContextStore::Hygiene).to receive(:new).and_return(instance_double(ContextStore::Hygiene, check: clean))
  end

  def add(body, by: admin, **options)
    described_class.add(workspace: workspace, kind: options.delete(:kind) || "fact", body: body, by: by,
                        source_type: options.delete(:source_type) || "user", **options)
  end

  it "applies a person's entry at once and logs who added it", :aggregate_failures do
    entry = add("We serve 400 teams.")
    expect(entry).to have_attributes(status: "active", created_by: admin)
    expect(entry.events.pluck(:action, :actor_type, :actor_id)).to eq([["added", "user", admin.id]])
  end

  it "returns the current entry instead of adding the same words twice" do
    first = add("We serve 400 teams.")
    expect(add("we serve 400  teams.")).to eq(first)
  end

  it "holds an agent's fact for approval but applies its voice card", :aggregate_failures do
    expect(add("We serve 400 teams.", by: run, source_type: "agent")).to have_attributes(status: "proposed",
                                                                                         created_by_agent: "context_steward")
    card = add("Short lines.", by: run, kind: "voice", source_type: "agent", source_ref: "voice_card", author: admin)
    expect(card.status).to eq("active")
  end

  it "supersedes the entry from the same source and retires it", :aggregate_failures do
    old = add("Short lines.", kind: "voice", source_ref: "voice_card", author: admin)
    new = add("Short lines, no emojis.", kind: "voice", source_ref: "voice_card", author: admin)
    expect(new.supersedes).to eq(old)
    expect(old.reload).to have_attributes(status: "retired", retired_reason: "superseded")
  end

  it "keeps the old entry until a proposed replacement is approved", :aggregate_failures do
    old = add("Short lines.", kind: "voice", source_ref: "voice_card", author: admin)
    contradicting = ContextStore::Hygiene::Check.new(duplicate: nil, contradicts: old)
    allow(ContextStore::Hygiene).to receive(:new).and_return(instance_double(ContextStore::Hygiene, check: contradicting))
    new = add("Long paragraphs.", by: run, kind: "voice", source_type: "agent", source_ref: "voice_card", author: admin)

    expect(new.status).to eq("proposed")
    expect(new.events.last.note).to start_with("May contradict")
    expect(old.reload.status).to eq("active")
    described_class.approve(new, by: admin)
    expect(old.reload.status).to eq("retired")
  end

  it "drops an agent's entry that Jev finds repeats a current one" do
    old = add("We serve 400 teams.")
    repeated = ContextStore::Hygiene::Check.new(duplicate: old, contradicts: nil)
    allow(ContextStore::Hygiene).to receive(:new).and_return(instance_double(ContextStore::Hygiene, check: repeated))
    expect { add("Four hundred teams use us.", by: run, source_type: "agent") }.not_to change(ContextEntry, :count)
  end

  it "revises a person's entry into a new version", :aggregate_failures do
    old = add("We serve 400 teams.", title: "Customers")
    new = described_class.revise(old, body: "We serve 450 teams.", by: admin)
    expect(new).to have_attributes(title: "Customers", supersedes: old, status: "active")
    expect(old.reload.status).to eq("retired")
  end

  it "refuses to revise an entry that comes from settings" do
    setting = add("Be plain.", kind: "rule", source_type: "setting", source_ref: "settings.ai_instructions", by: :system)
    expect { described_class.revise(setting, body: "Be loud.", by: admin) }.to raise_error(ContextStore::Refused)
  end

  it "rejects a proposal and records why", :aggregate_failures do
    proposal = add("We serve 400 teams.", by: run, source_type: "agent")
    described_class.reject(proposal, by: admin, note: "Out of date")
    expect(proposal.reload).to have_attributes(status: "rejected", retired_reason: "Out of date")
    expect(proposal.events.last).to have_attributes(action: "rejected", actor_type: "user")
  end
end
