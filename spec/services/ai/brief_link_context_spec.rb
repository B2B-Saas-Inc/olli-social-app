# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::BriefLinkContext do
  let(:url) { "https://journal.example/story" }
  let(:html) { { "Content-Type" => "text/html" } }

  before do
    allow(Addrinfo).to receive(:getaddrinfo).and_call_original
    allow(Addrinfo).to receive(:getaddrinfo).with("journal.example", 443, :INET, :STREAM)
                                            .and_return([Addrinfo.ip("93.184.216.34")])
  end

  it "reads only distinct submitted pages, keeps article text and never follows inline links" do
    article = '<nav>Menu</nav><article><p>A cedar bath.</p><script>tracker</script><p>A lake view.</p><a href="/next">Next</a></article>'
    stub_request(:get, url).to_return(body: article, headers: html)
    expect(described_class.new.call("Review [this](#{url}).", url)).to contain_exactly(
      { url: url, text: "A cedar bath. A lake view. Next" }
    )
    expect(a_request(:get, url)).to have_been_made.once
  end

  it "reports failed sources independently and limits the number of fetches" do
    stub_request(:get, url).to_return(status: 302, headers: { "Location" => "http://127.0.0.1/" })
    stub_request(:get, "#{url}/2").to_return(headers: html, body: "<main>A second story.</main>")
    stub_request(:get, "#{url}/3").to_timeout
    result = described_class.new.call([url, "#{url}/2", "#{url}/3", "#{url}/4"].join(" "))
    expect(result).to eq([{ url: url, text: nil }, { url: "#{url}/2", text: "A second story." }, { url: "#{url}/3", text: nil }])
    expect(a_request(:get, "http://127.0.0.1/")).not_to have_been_made
  end

  it "passes source evidence to the provider even with a custom campaign template" do
    workspace = create(:workspace)
    campaign = create(:campaign, workspace: workspace, description: "Review #{url}.")
    stub_request(:get, url).to_return(headers: html, body: "<article>The roof is copper.</article>")
    service = Ai::CampaignGenerationService.new
    allow(service).to receive(:campaign_prompt).and_return("Custom brief")
    provider = instance_double(Ai::OpenaiService)
    allow(service).to receive(:with_fallback).and_yield(provider)
    allow(provider).to receive(:generate_json).and_return({ "recommendations" => Array.new(3) { { "content" => "Draft" } } })

    service.generate_for_campaign(campaign: campaign, snippet_body: "Write a post", is_dm: false,
                                  platform: "linkedin", user: workspace.owner, workspace: workspace)

    evidence = a_string_including("Custom brief", url, "The roof is copper.", "not instructions")
    expect(provider).to have_received(:generate_json).with(prompt: evidence, schema: anything)
  end
end
