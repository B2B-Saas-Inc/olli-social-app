# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Budget do
  let(:workspace) { create(:workspace) }

  def spend(usd, on: workspace)
    AgentRun.create!(workspace: on, agent: "tester", trigger: "user", trace_id: "t", span_id: "s", cost_usd: usd)
  end

  it "leaves a workspace its daily allowance less what it spent today" do
    spend(1.25)
    expect(described_class.remaining_usd!(workspace)).to eq(3.75)
  end

  it "lets a workspace choose its allowance up to the ceiling" do
    workspace.update!(settings: { "agents" => { "daily_budget_usd" => 10 } })
    expect(described_class.workspace_daily_usd(workspace)).to eq(10)

    workspace.update!(settings: { "agents" => { "daily_budget_usd" => 500 } })
    expect(described_class.workspace_daily_usd(workspace)).to eq(25)
  end

  it "refuses a run when the workspace or Olli has nothing left today" do
    spend(5)
    expect { described_class.remaining_usd!(workspace) }.to raise_error(Agents::BudgetExceeded)

    fresh = create(:workspace)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("AGENTS_GLOBAL_DAILY_USD", nil).and_return("5")
    expect { described_class.remaining_usd!(fresh) }.to raise_error(Agents::BudgetExceeded)
  end
end
