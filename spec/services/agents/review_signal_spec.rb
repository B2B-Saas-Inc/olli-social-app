# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::ReviewSignal do
  describe ".change_ratio" do
    it "is 0 for the same words and 1 for nothing shared", :aggregate_failures do
      expect(described_class.change_ratio("Ship it today", "Ship  it\ntoday")).to eq(0.0)
      expect(described_class.change_ratio("Ship it today", "Hello there")).to eq(1.0)
      expect(described_class.change_ratio("", "")).to eq(0.0)
    end

    it "counts the share of words changed" do
      expect(described_class.change_ratio("one two three four", "one two five four")).to eq(0.25)
    end
  end

  it "records nothing for a draft no agent wrote" do
    allow(Ai::Evals).to receive(:record)
    described_class.record(build(:draft), reviewer: build(:user), approved: true)
    expect(Ai::Evals).not_to have_received(:record)
  end
end
