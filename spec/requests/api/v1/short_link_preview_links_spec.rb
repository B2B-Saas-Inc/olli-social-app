# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Preview short links", :short_links do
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
    expect(query).to include("utm_source" => "linkedin", "utm_medium" => "organic", "utm_content" => "preview", "utm_id" => made_link.id)
    expect(made_link).to have_attributes(network: "preview", calendar_event_id: nil, destination_url: destination)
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

  it "leaves links no post has taken, and their clicks, out of the click report", :aggregate_failures do
    make
    ShortLinkClick.create!(short_link: made_link, workspace: workspace, clicked_at: 1.minute.ago, network: "preview", device: "desktop", bot: false)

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

  describe "when the post is sent" do
    let(:account) { create(:social_account, workspace: workspace, user: member, platform_name: "linkedin") }

    def publish(content = "Read #{destination}", **attributes)
      post "/v1/workspaces/#{workspace.slug}/social_posts",
           params: { social_account_ids: [account.id], content: content }.merge(attributes), headers: auth_headers_for(member), as: :json
      expect(response).to have_http_status(:success), response.body
      CalendarEvent.order(:created_at).last
    end

    it "sends the link the preview showed, tagged for the post, without its test clicks", :aggregate_failures do
      make({ social_account_id: account.id })
      shown = made["short_url"]
      link = made_link
      ShortLinkClick.create!(short_link: link, workspace: workspace, clicked_at: 1.minute.ago, network: "preview", device: "desktop", bot: false)

      event = publish(scheduled_for: 1.day.from_now.iso8601)
      sent = ShortLinks::Rewriter.new(event).call

      expect(sent.content).to eq("Read #{shown}")
      expect(link.reload).to have_attributes(calendar_event_id: event.id, network: "linkedin")
      expect(Rack::Utils.parse_query(URI.parse(link.target_url).query)).to include("utm_content" => event.id, "utm_id" => link.id)
      expect(link.clicks).to be_empty
    end

    it "keeps a scheduled post's link from a later preview", :aggregate_failures do
      make({ social_account_id: account.id })
      shown = made["short_url"]
      publish(scheduled_for: 1.day.from_now.iso8601)

      make({ social_account_id: account.id })

      expect(made["short_url"]).not_to eq(shown)
    end

    it "makes a new link when the post no longer goes where the preview did", :aggregate_failures do
      make({ social_account_id: account.id, link_settings: { utm: { utm_term: { value: "old", override: false } } } })
      shown = made["short_url"]

      sent = ShortLinks::Rewriter.new(publish(scheduled_for: 1.day.from_now.iso8601)).call

      expect(sent.content).not_to include(shown)
      expect(sent.content).to match(%r{\ARead https://olli\.link/[A-Za-z0-9]{7}\z})
    end
  end
end
