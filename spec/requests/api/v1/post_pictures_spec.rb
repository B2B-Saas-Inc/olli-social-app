# frozen_string_literal: true

require "rails_helper"

# Whose picture a post shows, and what the Feed and analytics say about a post.
RSpec.describe "Post pictures and who posted", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace, name: "Suomi Daily") }
  let(:owner) { workspace.owner }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }

  before do
    workspace.logo_attachment.attach(io: StringIO.new("logo"), filename: "logo.png", content_type: "image/png")
    owner.update!(photo_url: "https://img.example.com/owner.jpg")
  end

  def account(type, picture = nil, platform: "linkedin")
    create(:social_account, workspace: workspace, user: owner, platform_name: platform, account_type: type, avatar_url: picture)
  end

  def read(path)
    get "#{base}/#{path}", headers: auth_headers_for(owner)
    expect(response).to have_http_status(:ok)
    response.parsed_body["data"]
  end

  it "uses the network's picture until it expires, then the company's logo or the person's photo" do
    later = 1.week.from_now.to_i
    before = 1.week.ago.to_i
    fresh = ["https://scontent.xx.fbcdn.net/a.jpg?oe=#{later.to_s(16)}", "https://media.licdn.com/a?e=#{later}", "https://pbs.twimg.com/a.jpg"]
    stale = ["https://scontent.cdninstagram.com/a.jpg?oe=#{before.to_s(16)}", "https://media.licdn.com/a?e=#{before}", nil]

    expect(fresh.map { |url| account("organization", url).picture_url }).to eq(fresh)
    expect(stale.map { |url| account("organization", url).picture_url }).to all(include("/rails/active_storage/", "logo.png"))
    expect(stale.map { |url| account("personal", url).picture_url }).to all(eq("https://img.example.com/owner.jpg"))
  end

  it "says who posted, where and the post's picture in the Feed and analytics" do
    asset = image_asset(workspace, owner)
    event = create(:calendar_event, workspace: workspace, user: owner, social_account: account("organization"), platform: "linkedin",
                                    status: :published, scheduled_for: 1.day.ago, published_at: 1.day.ago, content: "Hei",
                                    external_post_url: "https://linkedin.com/feed/update/1", media_items: [{ "asset_id" => asset.id }])
    Feed::Items.new(workspace: workspace).sync_post!(event)

    item = read("feed_items").first["attributes"]
    expect(item).to include("platform" => "linkedin", "published_at" => event.published_at.iso8601)
    expect(item["posted_by"]).to include("account_type" => "organization", "avatar_url" => a_string_including("logo.png"))
    expect(item["media"]).to include("kind" => "image", "thumbnail_url" => a_string_including("/rails/active_storage/"))

    entry = read("analytics/posts?period=last_30_days")["posts"].first
    expect(entry.slice("posted_by", "media")).to eq(item.slice("posted_by", "media"))
  end

  it "names the company for a post that has no account, and points to the picture the Feed copied" do
    event = create(:calendar_event, workspace: workspace, user: owner, platform: "reddit", author_type: "organization", status: :published,
                                    scheduled_for: 1.day.ago, imported_at: Time.current)

    item = Feed::Items.new(workspace: workspace).sync_post!(event) || workspace.feed_items.last
    item.image.attach(io: StringIO.new("picture"), filename: "post.png", content_type: "image/png")

    entry = read("analytics/posts?period=last_30_days")["posts"].first
    expect(entry["feed_item_id"]).to eq(item.id)
    expect(entry["posted_by"]).to include("name" => "Suomi Daily", "avatar_url" => a_string_including("logo.png"))
    expect(entry["media"]).to be_nil
  end
end
