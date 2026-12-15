# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::Source do
  def resolve(query: {}, agent: "Mozilla/5.0", referrer: nil)
    described_class.resolve(query: query, agent: agent, referrer: referrer)
  end

  it "reads the source tag first, with short names allowed", :aggregate_failures do
    expect(resolve(query: { "s" => "ig" }).source).to eq("instagram")
    expect(resolve(query: { "s" => "tiktok" }, referrer: "https://www.linkedin.com/").source).to eq("tiktok")
  end

  it "ignores a source tag it does not know" do
    expect(resolve(query: { "s" => "<script>" }).source).to eq("direct")
    expect(described_class.known("direct")).to be_nil
  end

  it "recognises in-app browsers when there is no referrer", :aggregate_failures do
    result = resolve(agent: "Mozilla/5.0 (iPhone) Instagram 300.0 (iPhone14,2)")
    expect(result.source).to eq("instagram")
    expect(result.in_app).to eq("instagram")
    expect(resolve(agent: "Mozilla/5.0 musical_ly_2023 BytedanceWebview").source).to eq("tiktok")
  end

  it "classifies the referrer, and keeps only its host", :aggregate_failures do
    result = resolve(referrer: "https://www.threads.net/@acme/post/1?x=1")
    expect(result.source).to eq("threads")
    expect(result.referrer_host).to eq("threads.net")
    expect(resolve(referrer: "https://news.example.org/story").source).to eq("other")
    expect(resolve.source).to eq("direct")
  end

  it "keeps the page's own UTM values, trimmed" do
    result = resolve(query: { "utm_source" => "newsletter", "utm_campaign" => "x" * 300 })
    expect(result.utm_source).to eq("newsletter")
    expect(result.utm_campaign.length).to eq(100)
  end
end
