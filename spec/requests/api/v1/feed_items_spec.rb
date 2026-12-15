# frozen_string_literal: true

require "rails_helper"

# The Feed (spec 6, 12.1) and its phase 1 acceptance checks (18.1).
RSpec.describe "Feed items", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:other_member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }

  # Each page names itself as its canonical address, as most do.
  before do
    allow_any_instance_of(LinkPreview).to receive(:read) do |_preview, url| # rubocop:disable RSpec/AnyInstance
      LinkPreview::Result.new(url: url, canonical_url: url.sub(/[?#].*/, ""), title: "The story",
                              description: "What happened.", site_name: "News Example", image_url: nil)
    end
  end

  def clip(user, url: "https://news.example/story", **extra)
    post "#{base}/feed_items", params: { feed_item: { url: url, **extra } }, headers: auth_headers_for(user), as: :json
    response.parsed_body
  end

  def data = response.parsed_body["data"]
  def attributes = data["attributes"]

  describe "telemetry" do
    it "sends how long an item waited when it is approved or dismissed, once, from the API" do
      allow(PosthogService).to receive(:capture)
      clip(member)
      id = data["id"]
      FeedItem.find(id).update_columns(created_at: 95.minutes.ago)

      post "#{base}/feed_items/#{id}/approve", headers: auth_headers_for(admin), as: :json

      expect(PosthogService).to have_received(:capture).with(
        hash_including(event: "feed_item_approved",
                       properties: hash_including(source_type: "clip", minutes_waiting: 95, role: "admin", plan: "free"))
      ).once
    end
  end

  describe "picture alt text" do
    it "keeps the page's own description of its picture" do
      allow_any_instance_of(LinkPreview).to receive(:read) do |_preview, url| # rubocop:disable RSpec/AnyInstance
        LinkPreview::Result.new(url: url, canonical_url: url, title: "The story", site_name: "News Example",
                                image_url: "https://news.example/cover.png", image_alt: "A chart of weekly reach")
      end
      allow(Feed::ImageJob).to receive(:perform_later)

      clip(admin)

      expect(attributes["image_alt"]).to eq("A chart of weekly reach")
    end
  end

  describe "clipping" do
    it "keeps a member's clip waiting and approves an admin's at once" do
      clip(member, quote: "A line worth quoting", note: "For the sales team")
      expect(response).to have_http_status(:created)
      expect(attributes).to include("status" => "pending", "source_type" => "clip", "title" => "The story",
                                    "quote" => "A line worth quoting", "note" => "For the sales team")

      clip(admin, url: "https://other.example/post")
      expect(response).to have_http_status(:created)
      expect(attributes["status"]).to eq("approved")
      expect(attributes.dig("approved_by", "id")).to eq(admin.id)
    end

    it "refuses a link that is already approved, naming the existing item" do
      clip(admin)
      existing = data["id"]

      clip(member, url: "https://www.news.example/story/?utm_source=linkedin#top")

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["error"]).to include("code" => "DUPLICATE")
      expect(response.parsed_body.dig("error", "details", "existing_id")).to eq(existing)
    end

    it "adds a second clip of a waiting link to the waiting item" do
      clip(member, quote: "First")
      first = data["id"]

      clip(other_member, note: "Me too")

      expect(data["id"]).to eq(first)
      expect(FeedItem.count).to eq(1)
      expect(attributes["additional_clips"].first).to include("note" => "Me too")
      expect(attributes["additional_clips"].first.dig("submitted_by", "id")).to eq(other_member.id)
    end

    it "limits the quote to 500 characters and the note to 140" do
      clip(member, quote: "a" * 501)
      expect(response).to have_http_status(:unprocessable_content)

      clip(member, note: "a" * 141)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "refuses an address that is not a web address" do
      clip(member, url: "file:///etc/passwd")
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "keeps a clip whose page could not be read, with the metadata the extension sent" do
      allow_any_instance_of(LinkPreview).to receive(:read).and_raise(PublicWebFetch::Unavailable) # rubocop:disable RSpec/AnyInstance

      clip(member, url: "https://paywalled.example/a", origin: "extension",
                   page_metadata: { title: "Seen in the browser", site_name: "Paywalled" })

      expect(response).to have_http_status(:created)
      expect(attributes).to include("title" => "Seen in the browser", "clip_origin" => "extension")
    end

    it "tells admins once an hour that items are waiting" do
      admin
      admins = workspace.admin_members.count
      expect { clip(member) }.to change { Notification.where(notification_type: "feed_item_pending").count }.by(admins)
      expect { clip(member, url: "https://news.example/two") }
        .not_to(change { Notification.where(notification_type: "feed_item_pending").count })
    end
  end

  describe "previewing a link" do
    it "returns what the page says without saving anything" do
      post "#{base}/feed_items/preview", params: { url: "https://news.example/story" }, headers: auth_headers_for(member), as: :json

      expect(response).to have_http_status(:ok)
      expect(attributes).to include("title" => "The story", "site_name" => "News Example", "existing_item_id" => nil)
      expect(FeedItem.count).to eq(0)
    end

    it "refuses a page that could not be read" do
      allow_any_instance_of(LinkPreview).to receive(:read).and_raise(PublicWebFetch::Unavailable) # rubocop:disable RSpec/AnyInstance

      post "#{base}/feed_items/preview", params: { url: "http://169.254.169.254/" }, headers: auth_headers_for(member), as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "listing" do
    it "shows approved items to everyone, pinned first" do
      clip(admin, url: "https://a.example/1")
      older = data["id"]
      clip(admin, url: "https://a.example/2")
      post "#{base}/feed_items/#{older}/pin", headers: auth_headers_for(admin)

      get "#{base}/feed_items", headers: auth_headers_for(member)

      expect(response.parsed_body["data"].first["id"]).to eq(older)
      expect(response.parsed_body.dig("meta", "counts", "approved")).to eq(2)
    end

    it "shows admins every waiting item and members only their own" do
      clip(member, url: "https://a.example/mine")
      clip(other_member, url: "https://a.example/theirs")

      get "#{base}/feed_items", params: { status: "pending" }, headers: auth_headers_for(admin)
      expect(response.parsed_body["data"].size).to eq(2)

      get "#{base}/feed_items", params: { status: "pending" }, headers: auth_headers_for(member)
      expect(response.parsed_body["data"].map { |i| i.dig("attributes", "url") }).to eq(["https://a.example/mine"])
      expect(response.parsed_body.dig("meta", "counts", "pending")).to eq(1)
    end

    it "does not show another member's waiting clip" do
      clip(other_member)
      get "#{base}/feed_items/#{data["id"]}", headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)
    end

    it "filters by source" do
      clip(admin)
      get "#{base}/feed_items", params: { source: "rss" }, headers: auth_headers_for(member)
      expect(response.parsed_body["data"]).to be_empty
      get "#{base}/feed_items", params: { source: "clip" }, headers: auth_headers_for(member)
      expect(response.parsed_body["data"].size).to eq(1)
    end
  end

  describe "posts in the list" do
    it "shows a post's impressions and who asked the team to amplify it" do
      event = create(:calendar_event, workspace: workspace, user: admin, status: :published,
                                      external_post_id: "urn:li:activity:42", linkedin_metrics: { "views" => 1234 })
      workspace.amplification_posts.create!(original_post_id: "urn:li:activity:42", platform: "linkedin", submitted_by: admin)
      workspace.feed_items.create!(source_type: "company_post", source_id: event.id, status: "approved", approved_at: Time.current,
                                   url: "https://www.linkedin.com/feed/update/urn:li:activity:42",
                                   canonical_url: "https://linkedin.com/feed/update/urn:li:activity:42", body_text: "A post")

      get "#{base}/feed_items", headers: auth_headers_for(member)

      attributes = response.parsed_body["data"].first["attributes"]
      expect(attributes["calendar_event_id"]).to eq(event.id)
      expect(attributes["impressions"]).to eq(1234)
      expect(attributes["amplify_requested_by"]).to include("id" => admin.id)
    end

    it "leaves both empty for a clip" do
      clip(admin)
      get "#{base}/feed_items", headers: auth_headers_for(member)
      expect(response.parsed_body["data"].first["attributes"]).to include("impressions" => nil, "amplify_requested_by" => nil)
    end
  end

  describe "approving, dismissing and restoring" do
    let!(:waiting_id) { clip(member)["data"]["id"] }

    it "lets an admin approve, and tells the clipper" do
      expect { post "#{base}/feed_items/#{waiting_id}/approve", headers: auth_headers_for(admin) }
        .to change { Notification.where(user: member, notification_type: "feed_item_approved").count }.by(1)
      expect(attributes["status"]).to eq("approved")
    end

    it "does not let a member approve" do
      post "#{base}/feed_items/#{waiting_id}/approve", headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)
    end

    it "lets the clipper withdraw their own waiting clip, but not someone else's" do
      post "#{base}/feed_items/#{waiting_id}/dismiss", headers: auth_headers_for(other_member)
      expect(response).to have_http_status(:forbidden)

      post "#{base}/feed_items/#{waiting_id}/dismiss", headers: auth_headers_for(member)
      expect(attributes["status"]).to eq("dismissed")
    end

    it "lets an admin dismiss and tells the clipper, then restore within 30 days" do
      expect { post "#{base}/feed_items/#{waiting_id}/dismiss", headers: auth_headers_for(admin) }
        .to change { Notification.where(user: member, notification_type: "feed_item_dismissed").count }.by(1)

      post "#{base}/feed_items/#{waiting_id}/restore", headers: auth_headers_for(admin)
      expect(attributes["status"]).to eq("approved")

      post "#{base}/feed_items/#{waiting_id}/dismiss", headers: auth_headers_for(admin)
      FeedItem.find(waiting_id).update!(dismissed_at: 31.days.ago)
      post "#{base}/feed_items/#{waiting_id}/restore", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "lets the same link be clipped again once dismissed" do
      post "#{base}/feed_items/#{waiting_id}/dismiss", headers: auth_headers_for(admin)
      clip(member)
      expect(response).to have_http_status(:created)
      expect(data["id"]).not_to eq(waiting_id)
    end

    it "pins only approved items, for admins" do
      post "#{base}/feed_items/#{waiting_id}/pin", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:unprocessable_content)

      post "#{base}/feed_items/#{waiting_id}/approve", headers: auth_headers_for(admin)
      post "#{base}/feed_items/#{waiting_id}/pin", headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)

      post "#{base}/feed_items/#{waiting_id}/pin", headers: auth_headers_for(admin)
      expect(attributes["pinned"]).to be(true)
      delete "#{base}/feed_items/#{waiting_id}/pin", headers: auth_headers_for(admin)
      expect(attributes["pinned"]).to be(false)
    end
  end

  describe "pictures" do
    it "serves the stored picture whole, with its size for the card" do
      clip(admin)
      item = FeedItem.find(data["id"])
      png = Rails.root.join("spec/fixtures/files/studio_post.png").binread
      item.image.attach(io: StringIO.new(png), filename: "a.png", content_type: "image/png")
      item.update!(image_width: 1200, image_height: 630)

      get "#{base}/feed_items/#{item.id}", headers: auth_headers_for(member)
      expect(attributes).to include("image_width" => 1200, "image_height" => 630,
                                    "image_path" => "/v1/workspaces/#{workspace.id}/feed_items/#{item.id}/image")

      get "#{base}/feed_items/#{item.id}/image", headers: auth_headers_for(member)
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("image/png")
      expect(response.body.bytesize).to eq(png.bytesize)
    end

    it "answers 404 when there is no picture" do
      clip(admin)
      get "#{base}/feed_items/#{data["id"]}/image", headers: auth_headers_for(member)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "settings" do
    it "lets anyone read them and only admins change them" do
      get "#{base}/feed_settings", headers: auth_headers_for(member)
      expect(attributes).to eq("approve_company_posts" => true, "hold_member_posts" => true, "hold_rss_items" => true)

      patch "#{base}/feed_settings", params: { feed_settings: { hold_rss_items: false } }, headers: auth_headers_for(member), as: :json
      expect(response).to have_http_status(:forbidden)

      patch "#{base}/feed_settings", params: { feed_settings: { hold_rss_items: false } }, headers: auth_headers_for(admin), as: :json
      expect(attributes).to include("hold_rss_items" => false, "approve_company_posts" => true)
    end
  end

  it "answers 404 when the module is off" do
    allow(FeatureFlagService).to receive(:evaluate).and_return({})
    get "#{base}/feed_items", headers: auth_headers_for(member)
    expect(response).to have_http_status(:not_found)
  end
end
