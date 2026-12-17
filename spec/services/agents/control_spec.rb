# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Control do
  let(:workspace) { create(:workspace) }

  def flags(*on)
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| on.include?(name) }
  end

  it "allows an agent only when agents are on for the workspace" do
    flags
    expect(described_class.allowed?("writer", workspace)).to be(false)

    flags("ai-agents")
    expect(described_class.allowed?("writer", workspace)).to be(true)
  end

  it "stops every agent, or one, by kill switch" do
    flags("ai-agents", "ai-agents-halt-writer")
    expect(described_class.allowed?("writer", workspace)).to be(false)
    expect(described_class.allowed?("scheduler", workspace)).to be(true)

    flags("ai-agents", "ai-agents-halt")
    expect { described_class.ensure_allowed!("scheduler", workspace) }
      .to raise_error(Agents::Halted, "All agents are stopped.")
  end
end
