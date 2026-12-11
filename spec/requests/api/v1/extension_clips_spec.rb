# frozen_string_literal: true

require "rails_helper"

# Clipping from the browser extension (spec 14.2) and the phase 5 acceptance
# check (18.1): each of the three context-menu entries creates a clip, through
# the same service and rules as a clip made in the app.
RSpec.describe "Extension clips", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }

  def headers_for(user)
    token = user.extension_tokens.create!(workspace: workspace)
    { "X-Olli-Extension-Token" => token.raw_token }
  end

  def clip(user, **body)
    post "/v1/extension/clips", params: { url: "https://news.example/story", **body }, headers: headers_for(user), as: :json
    response.parsed_body
  end

  def readable_page
    allow_any_instance_of(LinkPreview).to receive(:read) do |_preview, url| # rubocop:disable RSpec/AnyInstance
      LinkPreview::Result.new(url: url, canonical_url: url.sub(/[?#].*/, ""), title: "The story",
                              description: "What happened.", site_name: "News Example",
                              image_url: "https://news.example/og.png")
    end
  end

  before { readable_page }

  describe "the three context-menu entries" do
    it "clips the page, with the page's own preview" do
      body = clip(member, entry: "page")

      expect(response).to have_http_status(:created)
      item = FeedItem.find(body.dig("data", "id"))
      expect(item).to have_attributes(source_type: "clip", clip_origin: "extension", status: "pending",
                                      title: "The story", image_source_url: "https://news.example/og.png",
                                      submitted_by: member)
      expect(body["data"]).to include("status" => "pending", "app_url" => "https://app.ollisocial.com/feed?tab=approvals&item=#{item.id}")
    end

    it "clips a selection, which becomes the quote" do
      clip(member, entry: "selection", quote: "  The line worth sharing.  ")

      expect(response).to have_http_status(:created)
      expect(FeedItem.sole.quote).to eq("The line worth sharing.")
    end

    it "clips an image, which becomes the picture, fetched by the server rather than trusted" do
      expect do
        clip(member, entry: "image", image_url: "https://cdn.news.example/chart.png")
      end.to have_enqueued_job(Feed::ImageJob)

      expect(response).to have_http_status(:created)
      expect(FeedItem.sole.image_source_url).to eq("https://cdn.news.example/chart.png")
      expect(FeedItem.sole.image).not_to be_attached
    end

    it "keeps the page's picture when the chosen one is not a web address" do
      clip(member, entry: "image", image_url: "data:image/png;base64,AAAA")

      expect(FeedItem.sole.image_source_url).to eq("https://news.example/og.png")
    end
  end

  it "approves an admin's clip at once, as in the app" do
    body = clip(admin, note: "For the founders")

    expect(body.dig("data", "status")).to eq("approved")
    expect(FeedItem.sole).to have_attributes(approved_by: admin, note: "For the founders")
    expect(body.dig("data", "app_url")).to eq("https://app.ollisocial.com/feed?item=#{FeedItem.sole.id}")
  end

  it "adds a second clip of a waiting link to it, and says so" do
    first = clip(member, quote: "First")
    second = clip(member, note: "Me too")

    expect(second.dig("data", "id")).to eq(first.dig("data", "id"))
    expect(first.dig("data", "merged")).to be(false)
    expect(second.dig("data", "merged")).to be(true)
    expect(FeedItem.sole.additional_clips.last).to include("note" => "Me too")
  end

  it "refuses a link already in the feed, with a link to it" do
    clip(admin)
    existing = FeedItem.sole

    body = clip(member, url: "https://www.news.example/story/?utm_source=linkedin")

    expect(response).to have_http_status(:conflict)
    expect(body["error"]).to include("code" => "DUPLICATE", "message" => "This link is already in the feed.")
    expect(body.dig("error", "details")).to include("existing_id" => existing.id,
                                                    "app_url" => "https://app.ollisocial.com/feed?item=#{existing.id}")
  end

  it "uses what the extension read only when the server cannot read the page" do
    allow_any_instance_of(LinkPreview).to receive(:read).and_raise(PublicWebFetch::Unavailable) # rubocop:disable RSpec/AnyInstance

    clip(member, url: "https://intranet.example/memo",
                 page_metadata: { title: "Quarterly memo", site_name: "Intranet", image_url: "/cover.png" })

    expect(response).to have_http_status(:created)
    expect(FeedItem.sole).to have_attributes(title: "Quarterly memo", site_name: "Intranet",
                                             image_source_url: "https://intranet.example/cover.png")
  end

  it "refuses an address that is not a web page" do
    body = clip(member, url: "chrome://extensions")

    expect(response).to have_http_status(:unprocessable_content)
    expect(body.dig("error", "code")).to eq("INVALID")
  end

  it "needs a valid token" do
    post "/v1/extension/clips", params: { url: "https://news.example/story" }, as: :json
    expect(response).to have_http_status(:unauthorized)

    post "/v1/extension/clips", params: { url: "https://news.example/story" },
                                headers: { "X-Olli-Extension-Token" => "nope" }, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(FeedItem.count).to eq(0)
  end

  it "answers 404 while the Feed is off for the workspace" do
    FeatureFlagOverride.create!(workspace: workspace, flag_name: "feed", enabled: false)

    body = clip(member)

    expect(response).to have_http_status(:not_found)
    expect(body.dig("error", "code")).to eq("module_disabled")
    expect(FeedItem.count).to eq(0)
  end

  it "records the clip as feed_item_clipped from the extension" do
    allow(PosthogService).to receive(:capture)

    clip(member, entry: "selection", quote: "A line")

    expect(PosthogService).to have_received(:capture).with(
      hash_including(event: "feed_item_clipped",
                     properties: hash_including(origin: "extension", entry: "selection", auto_approved: false,
                                                has_quote: true, has_note: false, has_image: true))
    )
  end

  describe "status" do
    it "tells the popup whether the Feed is on and where a clip lands" do
      get "/v1/extension/status", headers: headers_for(member)
      expect(response.parsed_body.dig("data", "feed")).to eq("enabled" => true, "can_clip" => true,
                                                             "clips_approved_at_once" => false)
      expect(response.parsed_body.dig("data", "app_url")).to eq("https://app.ollisocial.com")

      get "/v1/extension/status", headers: headers_for(admin)
      expect(response.parsed_body.dig("data", "feed", "clips_approved_at_once")).to be(true)
    end

    it "says the Feed is off when it is" do
      FeatureFlagOverride.create!(workspace: workspace, flag_name: "feed", enabled: false)

      get "/v1/extension/status", headers: headers_for(member)

      expect(response.parsed_body.dig("data", "feed", "enabled")).to be(false)
    end
  end
end
