# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Meter do
  it "estimates cost from tokens and stops at its limit" do
    meter = described_class.new(limit_usd: 0.01)
    meter.charge!(provider: :anthropic, input_tokens: 1000, output_tokens: 1000)

    expect(meter.cost_usd).to eq(0.018)
    expect(meter.input_tokens).to eq(1000)
    expect { meter.check! }.to raise_error(Agents::BudgetExceeded)
  end

  it "charges an unknown provider at the dearest rate" do
    expect(described_class.estimate_usd(provider: :mystery, input_tokens: 1000, output_tokens: 1000))
      .to eq(described_class.estimate_usd(provider: :anthropic, input_tokens: 1000, output_tokens: 1000))
  end
end
