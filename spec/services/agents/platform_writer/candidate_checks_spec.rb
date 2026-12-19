# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::PlatformWriter::CandidateChecks do
  let(:workspace) { create(:workspace, settings: { "brand_block_list" => ["synergy"] }) }

  def problems(text, platform: "linkedin", given: "")
    described_class.new(spec: Platforms.spec(platform), workspace: workspace,
                        sources: [{ "url" => "https://example.com/news/", "text" => "Apply at https://jobs.example.com/lisbon" }],
                        given: given).call(text).problems
  end

  it "passes a plain post that links only to its source" do
    expect(problems("We opened in Lisbon. Details: https://example.com/news")).to be_empty
  end

  it "catches what code can see", :aggregate_failures do
    expect(problems("Real synergy here.")).to include(/blocked words: synergy/)
    expect(problems("Hi [Customer Name], welcome.")).to include(/placeholder/)
    expect(problems("Read https://made-up.example/x")).to include(%r{Links you weren't given: made-up.example/x})
    expect(problems("**Big news** today")).to include(/markdown/)
    expect(problems("One #a #b #c #d")).to include(/4 hashtags/)
    expect(problems("x" * 281, platform: "twitter")).to include(/281 characters; X allows 280/)
  end

  it "holds each network to its own rules", :aggregate_failures do
    expect(problems("Apply at https://jobs.example.com/lisbon", platform: "instagram")).to include(/carry no links/)
    expect(problems("**Big news** today", platform: "facebook")).to include(/Facebook shows markdown/)
    expect(problems("Lisbon " * 43, platform: "bluesky")).to include(/301 characters; Bluesky allows 300/)
    expect(problems(("Lisbon " * 43).strip, platform: "bluesky")).to be_empty
  end

  it "allows any link the writer was given, written any usual way", :aggregate_failures do
    expect(problems("Details: http://www.Example.com/news?utm_source=x")).to be_empty
    expect(problems("Apply: https://jobs.example.com/lisbon/")).to be_empty
    expect(problems("Sign up: https://growthcast.app/start", given: "Goal: launch, link https://growthcast.app/start"))
      .to be_empty
    expect(problems("Sign up: https://growthcast.app/other", given: "link https://growthcast.app/start"))
      .to include(/weren't given/)
  end

  it "doesn't take a hashtag or a word containing a blocked word for one", :aggregate_failures do
    expect(problems("#Lisbon\nSynergystic is not a word.")).to be_empty
  end
end
