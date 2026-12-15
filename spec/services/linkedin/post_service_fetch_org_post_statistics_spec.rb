# frozen_string_literal: true

require "rails_helper"

RSpec.describe Linkedin::PostService, "#fetch_org_post_statistics" do
  let(:integration) { create(:integration) }
  let(:service) { described_class.new(integration) }
  let(:statistics_url) { %r{\Ahttps://api\.linkedin\.com/rest/organizationalEntityShareStatistics\?} }

  # The breaker is shared by the whole process; keep it out of these requests.
  before { allow(Rails.application.config.circuit_breakers[:linkedin]).to receive(:call).and_yield }

  def answer(*elements)
    { status: 200, body: { elements: elements }.to_json }
  end

  def element(key, urn, impressions, clicks)
    { key => urn, totalShareStatistics: { impressionCount: impressions, clickCount: clicks } }
  end

  # WebMock treats "(" and "%28" as the same, and LinkedIn does not, so this
  # reads the request line as Net::HTTP is given it.
  def record_request_paths
    paths = []
    allow(Net::HTTP).to receive(:new).and_wrap_original do |build, *args|
      build.call(*args).tap do |http|
        allow(http).to receive(:request).and_wrap_original do |send_request, request, *rest, &block|
          paths << request.path
          send_request.call(request, *rest, &block)
        end
      end
    end
    paths
  end

  it "asks for shares and UGC posts in their own lists, with each URN escaped and the list syntax not" do
    stub_request(:get, statistics_url).to_return(answer)
    paths = record_request_paths

    service.fetch_org_post_statistics(42, ["urn:li:share:1", "urn:li:ugcPost:2", "urn:li:share:3"])

    expect(paths).to contain_exactly(
      "/rest/organizationalEntityShareStatistics?q=organizationalEntity&organizationalEntity=urn%3Ali%3Aorganization%3A42" \
      "&shares=List(urn%3Ali%3Ashare%3A1,urn%3Ali%3Ashare%3A3)",
      "/rest/organizationalEntityShareStatistics?q=organizationalEntity&organizationalEntity=urn%3Ali%3Aorganization%3A42" \
      "&ugcPosts=List(urn%3Ali%3AugcPost%3A2)"
    )
  end

  it "gives each post its own figures, and 0 to a post LinkedIn leaves out" do
    stub_request(:get, /shares=List/).to_return(answer(element(:share, "urn:li:share:1", 812, 9)))
    stub_request(:get, /ugcPosts=List/).to_return(answer(element(:ugcPost, "urn:li:ugcPost:2", 145, 2)))

    stats = service.fetch_org_post_statistics(42, ["urn:li:share:1", "urn:li:ugcPost:2", "urn:li:share:3"])

    expect(stats).to eq(
      "urn:li:share:1" => { impressions: 812, clicks: 9 },
      "urn:li:ugcPost:2" => { impressions: 145, clicks: 2 },
      "urn:li:share:3" => { impressions: 0, clicks: 0 }
    )
  end

  it "splits a long list into batches" do
    stub_request(:get, statistics_url).to_return(answer)
    paths = record_request_paths
    urns = (1..(described_class::POST_STATISTICS_BATCH + 1)).map { |n| "urn:li:share:#{n}" }

    service.fetch_org_post_statistics(42, urns)

    expect(paths.size).to eq(2)
  end

  it "makes no request without posts" do
    expect(service.fetch_org_post_statistics(42, [])).to eq({})
    expect(a_request(:get, statistics_url)).not_to have_been_made
  end
end
