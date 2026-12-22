# frozen_string_literal: true

require "rails_helper"

# Reddit posts a member adds from the browser extension: one post, seen in
# analytics, the Feed and amplification.
RSpec.describe "Extension Reddit posts", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:url) { "https://www.reddit.com/r/LearnFinnish/comments/1yqhb9a/some_quick_cheatsheets/?utm_source=share" }
  let(:insights) do
    { views: 18_000, upvotes: 242, upvote_ratio: 98, comments: 10, shares: 46, reposts: 1, awards: 1,
      top_countries: [{ name: "Finland", percent: 76.6 }, { name: "United States", percent: 6.1 }] }
  end

  def headers_for(user)
    { "X-Olli-Extension-Token" => user.extension_tokens.create!(workspace: workspace).raw_token }
  end

  def add(user, **body)
    params = { url: url, workspace_id: workspace.id, author_type: "personal", title: "Some quick cheatsheets",
               published_at: "2026-01-05T10:00:00Z", metrics: insights, **body }
    post "/v1/extension/reddit_posts", params: params, headers: headers_for(user), as: :json
    response.parsed_body
  end

  def options(user)
    get "/v1/extension/reddit_posts", params: { url: url }, headers: headers_for(user)
    response.parsed_body.dig("data", "workspaces")
  end

  describe "adding a post" do
    it "records it as a published post with Reddit's numbers" do
      body = add(member)

      expect(response).to have_http_status(:created)
      expect(body["data"]).to include("created" => true, "feed_status" => "pending", "amplified" => false,
                                      "app_url" => a_string_ending_with("/analytics?workspace=#{workspace.id}"))
      event = workspace.calendar_events.sole
      expect(event).to have_attributes(
        platform: "reddit", external_post_id: "1yqhb9a", author_type: "personal", user: member, title: "Some quick cheatsheets",
        external_post_url: "https://www.reddit.com/r/LearnFinnish/comments/1yqhb9a/some_quick_cheatsheets/",
        scheduled_for: Time.utc(2026, 1, 5, 10), status: "published"
      )
      expect(event.post_metrics).to include("views" => 18_000, "likes" => 242, "comments" => 10, "shares" => 46, "upvote_ratio" => 98,
                                            "reposts" => 1, "awards" => 1)
      expect(event.post_metrics["top_countries"].first).to eq("name" => "Finland", "percent" => 76.6)
    end

    it "updates the same post, and keeps a number that was not read this time" do
      add(member)
      body = add(member, title: nil, published_at: nil, metrics: { upvotes: 300 })

      expect(response).to have_http_status(:ok)
      expect(body.dig("data", "created")).to be(false)
      event = workspace.calendar_events.sole
      expect(event.post_metrics).to include("likes" => 300, "views" => 18_000)
      expect(event).to have_attributes(title: "Some quick cheatsheets", scheduled_for: Time.utc(2026, 1, 5, 10))
      expect(workspace.feed_items.count).to eq(1)
    end

    it "ignores numbers that cannot be real" do
      add(member, metrics: { views: 9_999_999_999, upvotes: -4, comments: "12", upvote_ratio: 140, shares: "many" })

      expect(workspace.calendar_events.sole.post_metrics.keys).to contain_exactly("comments", "synced_at")
    end

    it "refuses a post with no numbers, and an address that is not a Reddit post" do
      add(member, metrics: {})
      expect(response).to have_http_status(:unprocessable_content)

      ["https://www.reddit.com/r/LearnFinnish/", "https://reddit.com.evil.example/r/a/comments/1yqhb9a/",
       "http://www.reddit.com/r/a/comments/1yqhb9a/", "javascript:alert(1)"].each do |address|
        add(member, url: address)
        expect(response).to have_http_status(:unprocessable_content)
      end
      expect(CalendarEvent.count).to eq(0)
    end

    it "takes a picture only from Reddit" do
      add(member, image_url: "https://169.254.169.254/latest/meta-data")
      expect(FeedItem.sole.image_source_url).to be_nil

      add(member, url: "https://www.reddit.com/r/a/comments/zzz9/x/", image_url: "https://i.redd.it/abc.jpeg")
      expect(FeedItem.order(:created_at).last.image_source_url).to eq("https://i.redd.it/abc.jpeg")
    end

    it "never lets Reddit be scheduled" do
      event = build(:calendar_event, workspace: workspace, user: member, platform: "reddit")
      expect(event).not_to be_valid
      expect(event.errors[:platform]).to be_present
    end
  end

  describe "who may add what" do
    it "keeps company posts to admins" do
      add(member, author_type: "organization")
      expect(response).to have_http_status(:forbidden)

      add(admin, author_type: "organization")
      expect(response).to have_http_status(:created)
      expect(FeedItem.sole.source_type).to eq("company_post")
    end

    it "lets only the member who added a post, or an admin, update it" do
      add(member)
      add(member_of(workspace), metrics: { upvotes: 1 })
      expect(response).to have_http_status(:forbidden)
      expect(workspace.calendar_events.sole.post_metrics["likes"]).to eq(242)

      add(admin, author_type: "organization", metrics: { upvotes: 250 })
      expect(response).to have_http_status(:ok)
      expect(workspace.calendar_events.sole).to have_attributes(user: member, author_type: "organization")
      expect(FeedItem.sole.source_type).to eq("company_post")
    end

    it "lets a member update, but not relabel, a post an admin moved to the company" do
      add(member)
      add(admin, author_type: "organization")
      add(member, author_type: "personal")
      expect(response).to have_http_status(:forbidden)

      add(member, author_type: "organization", metrics: { upvotes: 260 })
      expect(response).to have_http_status(:ok)
      expect(workspace.calendar_events.sole.post_metrics["likes"]).to eq(260)
    end

    it "reaches the member's other workspaces, and no one else's" do
      other = create(:workspace)
      create(:workspace_membership, workspace: other, user: member, role: :member, status: :active)
      add(member, workspace_id: other.id)
      expect(response).to have_http_status(:created)
      expect(other.calendar_events.count).to eq(1)

      add(member, workspace_id: create(:workspace).id)
      expect(response).to have_http_status(:not_found)
    end

    it "needs a valid token" do
      post "/v1/extension/reddit_posts", params: { url: url }, headers: { "X-Olli-Extension-Token" => "nope" }, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "the workspaces offered" do
    it "says what the member may do in each and where the post already is" do
      stranger = create(:workspace)
      expect(options(member)).to contain_exactly(
        include("id" => workspace.id, "current" => true, "can_add_company" => false, "existing" => nil)
      )
      add(member)

      existing = options(admin).sole
      expect(existing).to include("can_add_company" => true)
      expect(existing["existing"]).to include("author_type" => "personal", "can_update" => true)
      expect(options(member).pluck("id")).not_to include(stranger.id)
    end
  end

  describe "the Feed" do
    it "holds a member's post when the workspace reviews them, but not an admin's" do
      expect(add(member).dig("data", "feed_status")).to eq("pending")
      expect(add(admin, url: "https://www.reddit.com/r/a/comments/zzz9/x/").dig("data", "feed_status")).to eq("approved")
    end

    it "turns a clip of the same link into the post" do
      allow_any_instance_of(LinkPreview).to receive(:read) do |_preview, address| # rubocop:disable RSpec/AnyInstance
        LinkPreview::Result.new(url: address, canonical_url: address.sub(/[?#].*/, ""), title: "Some quick cheatsheets",
                                description: nil, site_name: "Reddit", image_url: nil)
      end
      Feed::Items.new(workspace: workspace, user: member).clip!(url: url)
      clip = workspace.feed_items.sole
      add(admin)

      expect(workspace.feed_items.sole).to eq(clip)
      expect(clip.reload).to have_attributes(source_type: "member_post", source_id: workspace.calendar_events.sole.id, status: "approved")
    end
  end

  describe "amplification" do
    before { allow_any_instance_of(AmplificationPostPolicy).to receive(:create?).and_return(true) } # rubocop:disable RSpec/AnyInstance

    it "asks the team once, and carries views as reach" do
      teammate = member_of(workspace)
      expect(add(member, amplify: true).dig("data", "amplified")).to be(true)
      add(member, amplify: true, metrics: insights.merge(views: 20_000))

      post = workspace.amplification_posts.sole
      expect(post).to have_attributes(platform: "reddit", original_post_id: "1yqhb9a")
      expect(post.metrics).to include("impressions" => 20_000, "likes" => 242)
      expect(teammate.notifications.count).to eq(1)
    end

    it "never asks for votes on Reddit" do
      add(member, amplify: true)
      mail = AmplificationMailer.amplification_request(admin, workspace.amplification_posts.sole, workspace)

      expect(mail.text_part.decoded).to include("don't vote as a favor")
      expect(mail.text_part.decoded).not_to include("like it")
    end
  end

  it "counts in analytics, with its own coverage note" do
    add(member)
    sign_in_headers = auth_headers_for(admin)
    get "/v1/workspaces/#{workspace.slug}/analytics/posts", params: { period: "all_time" }, headers: sign_in_headers

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("reddit", "18000", "upvote_ratio")
    note = PostMetrics::Coverage.for(workspace).find { |entry| (entry[:platform] || entry["platform"]) == "reddit" }
    expect(note.to_s).to include("Chrome extension")
  end
end
