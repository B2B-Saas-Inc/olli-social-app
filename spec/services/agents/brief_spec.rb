# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Brief do
  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }

  def brief(**params)
    described_class.from(workspace: workspace, user: owner, params: { goal: "Our Lisbon office opens",
                                                                      platforms: ["linkedin"] }.merge(params))
  end

  it "writes as the person asking by default, and turns links and text into sources", :aggregate_failures do
    result = brief(sources: ["https://example.com/news", "We hired 12 people.", { url: "https://example.com/b" }])
    expect(result.authors).to eq([owner])
    expect(result.sources).to eq([{ "url" => "https://example.com/news" }, { "text" => "We hired 12 people." },
                                  { "url" => "https://example.com/b" }])
    expect(result.pairs).to eq([[owner, "linkedin"]])
  end

  it "refuses a brief with nothing to say, an unknown network or a stranger as author", :aggregate_failures do
    expect { brief(goal: " ") }.to raise_error(described_class::Invalid, /what the posts are about/)
    expect { brief(platforms: ["myspace"]) }.to raise_error(described_class::Invalid, /myspace/)
    expect { brief(author_ids: [create(:user).id]) }.to raise_error(described_class::Invalid, /members/)
  end

  it "refuses a campaign from another workspace" do
    other = create(:campaign, workspace: create(:workspace))
    expect { brief(campaign_id: other.id) }.to raise_error(described_class::Invalid, /campaign/)
  end
end
