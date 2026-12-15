# frozen_string_literal: true

require "rails_helper"

RSpec.describe Linkedin::MemberAnalyticsService do
  include ActiveSupport::Testing::TimeHelpers

  let(:integration) { create(:integration, access_token: "member-token") }
  let(:service) { described_class.new(integration) }
  let(:analytics_url) { %r{\Ahttps://api\.linkedin\.com/rest/memberCreatorPostAnalytics\?} }

  def answer(count)
    { status: 200, body: { elements: [{ count: count, metricType: "IMPRESSION" }], paging: { count: 10, start: 0 } }.to_json }
  end

  before do
    allow(Rails.application.config.circuit_breakers[:linkedin]).to receive(:call).and_yield
  end

  describe "#post_totals" do
    it "reads each metric of a share with the documented entity finder and version header" do
      stub_request(:get, analytics_url).to_return(**answer(7))

      expect(service.post_totals("urn:li:share:123")).to eq("impressions" => 7, "members_reached" => 7, "clicks" => 7)

      %w[IMPRESSION MEMBERS_REACHED LINK_CLICKS].each do |query_type|
        expect(
          a_request(:get, "https://api.linkedin.com/rest/memberCreatorPostAnalytics?q=entity&" \
                          "entity=(share:urn%3Ali%3Ashare%3A123)&queryType=#{query_type}&aggregation=TOTAL")
            .with(headers: { "Authorization" => "Bearer member-token", "LinkedIn-Version" => "202611",
                             "X-Restli-Protocol-Version" => "2.0.0" })
        ).to have_been_made.once
      end
    end

    it "uses the ugc union key for ugcPost URNs" do
      stub_request(:get, analytics_url).to_return(**answer(1))

      service.post_totals("urn:li:ugcPost:456")

      # WebMock shows the URN decoded; it is sent as urn%3Ali%3AugcPost%3A456.
      expect(a_request(:get, /entity=\(ugc:urn:li:ugcPost:456\)/)).to have_been_made.times(3)
    end

    it "keeps the other metrics when LinkedIn refuses one, and says which" do
      stub_request(:get, analytics_url).to_return(**answer(40))
      stub_request(:get, /queryType=LINK_CLICKS/)
        .to_return(status: 400, body: { message: "Unsupported query type" }.to_json)

      expect(service.post_totals("urn:li:share:1")).to eq("impressions" => 40, "members_reached" => 40)
      expect(service.refused).to eq("clicks" => "Unsupported query type (HTTP 400)")
    end

    it "raises when LinkedIn refuses the connection" do
      stub_request(:get, analytics_url).to_return(status: 403)

      expect { service.post_totals("urn:li:share:1") }.to raise_error(Faraday::ForbiddenError)
    end

    it "does not ask about URNs LinkedIn cannot analyse" do
      expect(service.post_totals("urn:li:activity:1")).to be_nil
      expect(service.post_totals("123")).to be_nil
      expect(a_request(:get, analytics_url)).not_to have_been_made
    end
  end

  describe "#profile_totals" do
    it "reads the member's own totals for the last 30 days, end exclusive" do
      travel_to Time.zone.local(2026, 12, 10, 9) do
        stub_request(:get, analytics_url).to_return(**answer(900))

        expect(service.profile_totals).to eq("impressions" => 900, "members_reached" => 900)
        expect(
          a_request(:get, "https://api.linkedin.com/rest/memberCreatorPostAnalytics?q=me&queryType=IMPRESSION&" \
                          "aggregation=TOTAL&dateRange=(start:(day:10,month:11,year:2026),end:(day:11,month:12,year:2026))")
        ).to have_been_made.once
      end
    end
  end

  describe "#fetch_follower_count" do
    it "reads memberFollowersCount for the token's member" do
      stub_request(:get, "https://api.linkedin.com/rest/memberFollowersCount?q=me")
        .to_return(status: 200, body: { elements: [{ memberFollowersCount: 321 }] }.to_json)

      expect(service.fetch_follower_count).to eq(321)
    end
  end
end
