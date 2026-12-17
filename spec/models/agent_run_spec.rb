# frozen_string_literal: true

require "rails_helper"

RSpec.describe AgentRun do
  let(:workspace) { create(:workspace) }

  def run!(**attributes)
    described_class.create!({ workspace: workspace, agent: "tester", trigger: "user", trace_id: SecureRandom.uuid,
                              span_id: SecureRandom.uuid }.merge(attributes))
  end

  it "accepts only known statuses and triggers" do
    expect(run!(status: "succeeded")).to be_finished
    expect { run!(status: "paused") }.to raise_error(ActiveRecord::RecordInvalid)
    expect { run!(trigger: "whim") }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "adds up what runs cost since a time, for one workspace or all" do
    other = create(:workspace)
    run!(cost_usd: 0.25)
    run!(cost_usd: 0.5)
    run!(cost_usd: 9, created_at: 2.days.ago)
    described_class.create!(workspace: other, agent: "tester", trigger: "user", trace_id: "t", span_id: "s",
                            cost_usd: 1)

    since = 1.day.ago
    expect(described_class.spent_usd(since: since, workspace: workspace)).to eq(0.75)
    expect(described_class.spent_usd(since: since)).to eq(1.75)
  end

  it "links a run to the run that started it" do
    parent = run!
    child = run!(parent_run: parent, trigger: "agent")

    expect(parent.child_runs).to eq([child])
  end

  it "goes when its workspace is deleted" do
    parent = run!
    run!(parent_run: parent, trigger: "agent")

    expect { workspace.destroy! }.to change(described_class, :count).by(-2)
  end
end
