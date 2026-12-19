# frozen_string_literal: true

require "rails_helper"

RSpec.describe Platforms do
  it "has a writer spec for every network that takes a text post, LinkedIn and X first" do
    expect(described_class.supported).to eq(%w[linkedin twitter facebook instagram threads bluesky])
  end

  it "lists the networks by name" do
    expect(described_class.names(connector: "or")).to eq("LinkedIn, X, Facebook, Instagram, Threads or Bluesky")
  end

  it "keeps every writer's band inside its network's limit", :aggregate_failures do
    described_class::SPECS.each_value do |spec|
      expect(spec.limit).to eq(Social::PostRules::TEXT_LIMITS.fetch(spec.platform))
      expect(spec.band.last).to be < spec.limit
    end
  end

  it "counts length as the network does" do
    expect(described_class.spec("twitter").length_of("Read this https://example.com/a/very/long/path")).to eq(33)
  end

  it "names the managed prompt per network and refuses an unknown one", :aggregate_failures do
    expect(described_class.spec("linkedin").prompt_name).to eq("agent_writer_linkedin")
    expect { described_class.spec("myspace") }.to raise_error(ArgumentError)
  end
end
