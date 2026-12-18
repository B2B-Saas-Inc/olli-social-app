# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Events::VoiceCardRefresh do
  let(:workspace) { create(:workspace) }
  let(:author) { member_of(workspace) }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    allow(Agents::ContextSteward).to receive(:run).and_return(:ran)
  end

  def refresh(new_posts: 3, cooldown: 1.day)
    described_class.new(workspace, author, event: "post_published", new_posts: new_posts, cooldown: cooldown).call
  end

  def card(at:)
    ContextEntry.create!(workspace: workspace, kind: "voice", body: "Short.", author: author, source_type: "agent",
                         source_ref: "voice_card", created_at: at)
  end

  it "writes a first card once the author has enough posts" do
    published_with_numbers(workspace, user: author, count: 3)
    refresh
    expect(Agents::ContextSteward).to have_received(:run)
      .with(workspace: workspace, user: nil, trigger: "event",
            input: { "author_ids" => [author.id], "event" => "post_published" })
  end

  it "refreshes a card only after enough new posts", :aggregate_failures do
    published_with_numbers(workspace, user: author, count: 4) # 1 to 4 days ago
    card(at: 2.5.days.ago)
    expect(refresh).to eq("card is current")

    expect(refresh(new_posts: 2)).to eq(:ran)
  end

  it "doesn't run twice within the cooldown, or for too few posts", :aggregate_failures do
    published_with_numbers(workspace, user: author, count: 2)
    expect(refresh).to eq("too few posts")

    published_with_numbers(workspace, user: author, count: 1)
    AgentRun.create!(workspace: workspace, agent: "context_steward", trigger: "schedule", status: "succeeded",
                     input: { "author_ids" => [author.id] }, trace_id: "t", span_id: "s")
    expect(refresh).to eq("ran recently")
    expect(Agents::ContextSteward).not_to have_received(:run)
  end

  it "does nothing where agents are off" do
    allow(FeatureFlagService).to receive(:enabled?).and_return(false)
    published_with_numbers(workspace, user: author, count: 3)
    expect(refresh).to eq("agent off")
  end
end
