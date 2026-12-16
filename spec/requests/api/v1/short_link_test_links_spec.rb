# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Test short links", :short_links do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:path) { "/v1/workspaces/#{workspace.slug}/short_links" }
  let(:destination) { "https://example.com/page" }

  def make(params = {}, by: member)
    post path, params: { url: destination, platform: "linkedin" }.merge(params), headers: auth_headers_for(by), as: :json
  end

  def made
    response.parsed_body["data"]
  end

  def made_link
    ShortLink.find_by!(code: made["short_url"].split("/").last)
  end

  it "makes a real link that goes where the post's link would", :aggregate_failures do
    make

    expect(response).to have_http_status(:created)
    expect(made["short_url"]).to match(%r{\Ahttps://olli\.link/[A-Za-z0-9]{7}\z})
    query = Rack::Utils.parse_query(URI.parse(made["target_url"]).query)
    expect(query).to include("utm_source" => "linkedin", "utm_medium" => "organic", "utm_content" => "test", "utm_id" => made_link.id)
    expect(made_link).to have_attributes(network: "test", calendar_event_id: nil, destination_url: destination)
  end

  it "applies the post's own UTM values and campaign" do
    campaign = create(:campaign, workspace: workspace, title: "Spring Launch")

    make({ campaign_id: campaign.id, link_settings: { utm: { utm_term: { value: "tried-out", override: false } } } })

    query = Rack::Utils.parse_query(URI.parse(made["target_url"]).query)
    expect(query).to include("utm_campaign" => "spring-launch", "utm_term" => "tried-out")
  end

  it "redirects", :aggregate_failures do
    make
    target = made["target_url"]

    get "/#{made_link.code}", headers: { "Host" => "olli.link" }

    expect(response).to have_http_status(:found)
    expect(response.location).to eq(target)
  end

  it "gives the same link back until something about it changes", :aggregate_failures do
    make
    first = made["short_url"]
    make
    expect(made["short_url"]).to eq(first)

    make({ link_settings: { utm: { utm_term: { value: "new", override: false } } } })
    expect(made["short_url"]).not_to eq(first)
  end

  it "leaves test links and their clicks out of the click report", :aggregate_failures do
    make
    ShortLinkClick.create!(short_link: made_link, workspace: workspace, clicked_at: 1.minute.ago, network: "test", device: "desktop", bot: false)

    get path, headers: auth_headers_for(member)

    data = response.parsed_body["data"]
    expect(data["links"]).to eq([])
    expect(data).to include("total_clicks" => 0, "by_network" => {})
  end

  it "refuses an address Olli can't shorten", :aggregate_failures do
    make({ url: "http://localhost/x" })

    expect(response).to have_http_status(:unprocessable_entity)
    expect(ShortLink.count).to eq(0)
  end

  it "refuses when short links aren't switched on" do
    ENV["SHORT_LINK_DOMAIN"] = ""

    make

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "refuses someone outside the workspace", :aggregate_failures do
    make(by: create(:user))

    expect(response).not_to have_http_status(:created)
    expect(ShortLink.count).to eq(0)
  end
end
