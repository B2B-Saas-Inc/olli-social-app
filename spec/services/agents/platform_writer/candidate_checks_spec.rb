# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::PlatformWriter::CandidateChecks do
  let(:workspace) { create(:workspace, settings: { "brand_block_list" => ["synergy"] }) }

  def problems(text, platform: "linkedin")
    described_class.new(spec: Platforms.spec(platform), workspace: workspace,
                        sources: [{ "url" => "https://example.com/news/" }]).call(text).problems
  end

  it "passes a plain post that links only to its source" do
    expect(problems("We opened in Lisbon. Details: https://example.com/news")).to be_empty
  end

  it "catches what code can see", :aggregate_failures do
    expect(problems("Real synergy here.")).to include(/blocked words: synergy/)
    expect(problems("Hi [Customer Name], welcome.")).to include(/placeholder/)
    expect(problems("Read https://made-up.example/x")).to include(/not in the sources/)
    expect(problems("**Big news** today")).to include(/markdown/)
    expect(problems("One #a #b #c #d")).to include(/4 hashtags/)
    expect(problems("x" * 281, platform: "twitter")).to include(/281 characters; X allows 280/)
  end

  it "doesn't take a hashtag or a word containing a blocked word for one", :aggregate_failures do
    expect(problems("#Lisbon\nSynergystic is not a word.")).to be_empty
  end
end
