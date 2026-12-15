# frozen_string_literal: true

require "rails_helper"

RSpec.describe ShortLinks::Utm do
  let(:values) do
    { "network_company" => "meta", "network" => "instagram", "campaign" => "Spring Launch", "post_id" => "e1",
      "publish_date" => "2026-12-09" }
  end
  let(:settings) { described_class.normalize(nil) }

  it "starts with the company as the source and the network as the source platform" do
    tagged = described_class.tag("https://example.com/p", settings, values)

    expect(Rack::Utils.parse_query(URI.parse(tagged).query)).to eq(
      "utm_source" => "meta", "utm_medium" => "organic", "utm_campaign" => "spring-launch", "utm_content" => "e1",
      "utm_source_platform" => "instagram"
    )
  end

  it "fills utm_id with the link's own UUID" do
    tagged = described_class.tag("https://example.com/p", settings, values.merge("link_id" => "0b5d6f5e-1c1a-4a59-9b1e-2f6c3f0f9a11"))

    expect(Rack::Utils.parse_query(URI.parse(tagged).query)["utm_id"]).to eq("0b5d6f5e-1c1a-4a59-9b1e-2f6c3f0f9a11")
  end

  it "puts a post's own values over the workspace's, ignoring unknown parameters" do
    effective = ShortLinks::PostUtm.effective(settings, { "utm_campaign" => { "value" => "black-friday", "override" => "true" },
                                                          "utm_nope" => { "value" => "x" } })

    expect(effective["utm_campaign"]).to eq("value" => "black-friday", "override" => true)
    expect(effective.keys).to eq(described_class::PARAMETERS)
  end

  it "keeps a value already in the link unless that parameter overrides it", :aggregate_failures do
    kept = described_class.tag("https://example.com/p?utm_source=newsletter&a=1", settings, values)
    expect(Rack::Utils.parse_query(URI.parse(kept).query)).to include("utm_source" => "newsletter", "a" => "1")

    overriding = settings.merge("utm_source" => { "value" => "{network_company}", "override" => true })
    replaced = described_class.tag("https://example.com/p?utm_source=newsletter", overriding, values)
    expect(Rack::Utils.parse_query(URI.parse(replaced).query)["utm_source"]).to eq("meta")
  end

  it "leaves out a parameter whose value comes out empty" do
    tagged = described_class.tag("https://example.com/p", settings, values.merge("campaign" => nil))

    expect(Rack::Utils.parse_query(URI.parse(tagged).query)).not_to have_key("utm_campaign")
  end

  it "mixes text and fields, and keeps the link's fragment" do
    custom = settings.merge("utm_term" => { "value" => "q4-{network}", "override" => false })

    expect(described_class.tag("https://example.com/p#top", custom, values)).to include("utm_term=q4-instagram").and end_with("#top")
  end

  it "refuses unknown parameters and fields", :aggregate_failures do
    expect(described_class.errors("utm_nope" => { "value" => "x" })).to eq(["utm_nope is not a UTM parameter we support"])
    expect(described_class.errors("utm_source" => { "value" => "{nope}" })).to eq(["utm_source uses unknown fields: nope"])
    expect(described_class.errors("utm_source" => { "value" => "{network}", "override" => true })).to be_empty
  end

  it "fills the fields for a post" do
    campaign = create(:campaign)
    event = build(:calendar_event, workspace: campaign.workspace, campaign: campaign,
                                   social_account: create(:social_account, workspace: campaign.workspace, platform_name: "threads"))

    expect(described_class.values_for(event, published_at: Time.utc(2026, 12, 9, 23)))
      .to include("network" => "threads", "network_company" => "meta", "campaign" => campaign.title, "publish_date" => "2026-12-09")
  end
end
