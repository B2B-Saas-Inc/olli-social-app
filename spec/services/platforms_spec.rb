# frozen_string_literal: true

require "rails_helper"

RSpec.describe Platforms do
  it "has a writer spec for LinkedIn and X only, for now" do
    expect(described_class.supported).to eq(%w[linkedin twitter])
  end

  it "counts length as the network does" do
    expect(described_class.spec("twitter").length_of("Read this https://example.com/a/very/long/path")).to eq(33)
  end

  it "names the managed prompt per network and refuses an unknown one", :aggregate_failures do
    expect(described_class.spec("linkedin").prompt_name).to eq("agent_writer_linkedin")
    expect { described_class.spec("myspace") }.to raise_error(ArgumentError)
  end
end
