# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Post numbers for every network in workspace analytics" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }

  def account_for(platform, scopes: [], **attributes)
    account = create(:social_account, workspace: workspace, user: member, platform_name: platform, **attributes)
    account.integration.update!(scopes: scopes)
    account
  end

  def analytics(path = "analytics/posts", **params)
    get "/v1/workspaces/#{workspace.slug}/#{path}", params: { period: "last_30_days", **params },
                                                    headers: auth_headers_for(member)
    expect(response).to have_http_status(:ok)
    response.parsed_body["data"]
  end

  before do
    create(:calendar_event, workspace: workspace, user: member, title: "LinkedIn", platform: "linkedin",
                            status: :published, scheduled_for: 3.days.ago,
                            linkedin_metrics: { "impressions" => 100, "likes" => 5, "comments" => 1, "shares" => 1 })
    published_post(account_for("bluesky"), "at://a", post_metrics: { "likes" => 4, "comments" => 2, "shares" => 1,
                                                                     "synced_at" => 1.hour.ago.utc.iso8601 })
    published_post(account_for("youtube"), "vid", external_post_url: "https://www.youtube.com/watch?v=vid",
                                                  post_metrics: { "views" => 300, "likes" => 10, "comments" => 3,
                                                                  "synced_at" => 1.hour.ago.utc.iso8601 })
    published_post(account_for("threads"), "t1")
  end

  it "totals every network, counting views as reach where a network has no impressions" do
    data = analytics

    expect(data).to include("total_impressions" => 400, "total_likes" => 19, "total_comments" => 6, "total_shares" => 2)
    expect(data["networks"].pluck("platform")).to eq(%w[linkedin threads bluesky youtube])
    expect(data["networks"].find { |n| n["platform"] == "threads" }).to include("posts" => 1, "posts_with_numbers" => 0)
  end

  it "lists each network's posts with their numbers and links" do
    posts = analytics["posts"].index_by { |post| post["platform"] }

    expect(posts["youtube"]).to include("impressions" => 300, "views" => 300, "likes" => 10,
                                        "url" => "https://www.youtube.com/watch?v=vid")
    expect(posts["bluesky"]).to include("likes" => 4, "impressions" => 0)
    expect(posts["threads"]["synced_at"]).to be_nil
  end

  it "names the counts a network did not give, so they are not shown as 0" do
    account = account_for("facebook", account_type: "organization")
    read_at = 1.hour.ago.utc.iso8601
    published_post(account, "777", post_metrics: { "comments" => 0, "synced_at" => read_at })
    published_post(account, "page1_1", post_metrics: { "comments" => 1, "shares" => 0, "synced_at" => read_at })

    data = analytics
    networks = data["networks"].index_by { |network| network["platform"] }
    video = data["posts"].find { |post| post["platform"] == "facebook" && post["comments"].zero? }

    expect(networks["facebook"]["unread"]).to eq(%w[impressions views likes])
    expect(video["unread"]).to eq(%w[impressions views likes shares])
    expect(networks["linkedin"]["unread"]).to eq([])
    expect(networks["threads"]["unread"]).to eq([])
  end

  it "shows mention tokens in a post's preview as the names they tag" do
    profile = create(:mention_profile, workspace: workspace, name: "Haus")
    workspace.calendar_events.find_by!(platform: "linkedin")
             .update_columns(content: "Welcome #{Mentions::Renderer.token(profile)} to the team")

    posts = analytics["posts"].index_by { |post| post["platform"] }

    expect(posts["linkedin"]["content_preview"]).to eq("Welcome Haus to the team")
  end

  it "narrows to one network" do
    data = analytics(platform: "youtube")

    expect(data["posts"].pluck("platform")).to eq(["youtube"])
    expect(data["total_impressions"]).to eq(300)
  end

  it "says which networks wait on a permission" do
    coverage = analytics["coverage"].index_by { |entry| entry["platform"] }

    expect(coverage["threads"]).to include("status" => "needs_permission", "missing_permission" => "threads_manage_insights")
    expect(coverage["bluesky"]).to include("status" => "ok", "sync" => "automatic")
  end

  it "says why the last read failed, and marks a network never read as failed" do
    account = account_for("facebook", account_type: "organization")
    published_post(account, "page1_99")
    account.integration.update!(platform_settings: {
                                  PostMetrics::Sync::PROBLEM => { "message" => "Requires pages_read_user_content (HTTP 403)",
                                                                  "failed" => true, "at" => Time.current.utc.iso8601 }
                                })

    facebook = analytics["coverage"].find { |entry| entry["platform"] == "facebook" }

    expect(facebook["status"]).to eq("failed")
    expect(facebook["message"]).to start_with("The last read failed. Requires pages_read_user_content (HTTP 403)")
    expect(facebook["message"]).to include("read_insights")
  end

  it "ranks top posts across networks on the dashboard" do
    data = analytics("analytics")

    expect(data["top_posts"].first).to include("platform" => "youtube", "impressions" => 300)
    expect(data["networks"].pluck("platform")).to include("youtube", "bluesky")
  end

  describe "syncing X by hand" do
    def sync_x
      post "/v1/workspaces/#{workspace.slug}/analytics/sync_x", headers: auth_headers_for(member)
    end

    it "allows it once a day", :x_on_plan do
      account_for("twitter")

      sync_x
      expect(response).to have_http_status(:accepted)

      sync_x
      expect(response).to have_http_status(:too_many_requests)
      expect(response.parsed_body.dig("error", "details", "next_sync_at")).to be_present
    end

    it "is refused for a plan without X" do
      account_for("twitter")

      sync_x

      expect(response).to have_http_status(:payment_required)
    end
  end
end
