# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::EventJob do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:author) { workspace.owner }
  let(:refresh) { instance_double(Agents::Events::VoiceCardRefresh, call: "card is current") }

  before { allow(Agents::Events::VoiceCardRefresh).to receive(:new).and_return(refresh) }

  it "refreshes the author's card after a publish, sparingly" do
    described_class.perform_now("post_published", workspace.id, author.id)
    expect(Agents::Events::VoiceCardRefresh).to have_received(:new)
      .with(workspace, author, event: "post_published", new_posts: 3, cooldown: 1.day)
  end

  it "refreshes the author's card after a new writing sample" do
    described_class.perform_now("writing_sample_added", workspace.id, author.id)
    expect(Agents::Events::VoiceCardRefresh).to have_received(:new)
      .with(workspace, author, event: "writing_sample_added", new_posts: 1, cooldown: 1.hour)
  end

  it "asks for new insights after a metrics sync" do
    insights = instance_double(Agents::Events::InsightRefresh, call: "ran recently")
    allow(Agents::Events::InsightRefresh).to receive(:new).with(workspace).and_return(insights)
    described_class.perform_now("metrics_synced", workspace.id)
    expect(insights).to have_received(:call)
  end

  it "starts nothing when agents are stopped" do
    allow(refresh).to receive(:call).and_raise(Agents::Halted, "All agents are stopped.")
    expect { described_class.perform_now("post_published", workspace.id, author.id) }.not_to raise_error
  end

  describe Agents::Events do
    it "queues an event a little later, so a burst is handled once" do
      expect { described_class.emit("post_published", workspace_id: workspace.id, user_id: author.id) }
        .to have_enqueued_job(Agents::EventJob).with("post_published", workspace.id, author.id)
        .at(a_value_within(5.seconds).of(15.minutes.from_now))
    end

    it "never raises for its caller" do
      allow(Rails.error).to receive(:report)
      expect(described_class.emit("no_such_event", workspace_id: workspace.id)).to be_nil
      expect(Rails.error).to have_received(:report)
    end

    it "is raised when someone adds a writing sample" do
      expect { WritingSample.create!(workspace: workspace, user: author, title: "Launch post", content: "We shipped.") }
        .to have_enqueued_job(Agents::EventJob).with("writing_sample_added", workspace.id, author.id)
    end
  end
end
