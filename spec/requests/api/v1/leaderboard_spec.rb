# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Leaderboard", type: :request do
  include_context "with every module on"

  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:teammate) { create(:user) }
  let(:path) { "/v1/workspaces/#{workspace.id}/leaderboard" }

  before do
    # The base controller requires a live subscription.
    plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |p|
      p.name = "Team"
      p.price_per_user_cents = 2900
      p.active = true
      p.features = []
      p.limits = {}
    end
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active,
                                  user_count: 1, price_per_user_cents: 2900)
    create(:workspace_membership, user: teammate, workspace: workspace)

    create(:draft, workspace: workspace, user: user)
    create(:calendar_event, workspace: workspace, user: teammate, status: :published,
                            linkedin_metrics: { "likes" => 4, "comments" => 2, "shares" => 1 })
    post = workspace.amplification_posts.create!(submitted_by: teammate, original_post_id: "p1", platform: "linkedin")
    post.amplification_participants.create!(user: user)
    # The factory's published post skips the publisher; the hourly sweep credits it.
    Points::Reconcile.new(workspace).call
  end

  # Scores come from the points ledger, the same entries as the redeemable balance.
  it "ranks members by drafts, published posts, amplifications and LinkedIn engagement" do
    get path, headers: auth_headers_for(user)

    expect(response).to have_http_status(:ok)
    entries = response.parsed_body["data"]
    # Joining without a verified or self-reported action earns nothing.
    expect(entries.map { |e| [e["user"]["id"], e["rank"], e["score"], e["trend"]] })
      .to eq([[teammate.id, 1, 14, "up"], [user.id, 2, 1, "up"]])
    expect(entries.first["engagement_breakdown"])
      .to eq("drafts" => 0, "published" => 1, "amplifications" => 0, "verified_amplifications" => 0,
             "self_reported_amplifications" => 0, "linkedin_likes" => 4, "linkedin_comments" => 2, "linkedin_shares" => 1,
             "linkedin_impressions" => 0, "linkedin_members_reached" => 0, "impressions_per_point" => 100,
             "points" => { "drafts" => 0, "published" => 3, "amplifications" => 0, "linkedin" => 11 })
    expect(UserPointBalance.find_by(user: teammate, workspace: workspace).total_earned).to eq(14)
  end

  it "counts verified and self-reported amplification separately" do
    post = workspace.amplification_posts.sole
    verified = post.amplification_actions.create!(workspace: workspace, user: user, platform: "linkedin", kind: "repost",
                                                  status: "verified", proof_id: "urn:li:share:9", verified_at: Time.current)
    reported = post.amplification_actions.create!(workspace: workspace, user: user, platform: "facebook", kind: "share",
                                                  status: "self_reported")
    [verified, reported].each { |action| Points::Ledger.new.amplification(action) }

    get path, headers: auth_headers_for(user)

    mine = response.parsed_body["data"].find { |e| e["user"]["id"] == user.id }
    expect(mine["score"]).to eq(1 + 3 + 1)
    expect(mine["engagement_breakdown"]).to include("amplifications" => 2, "verified_amplifications" => 1,
                                                    "self_reported_amplifications" => 1)
    expect(UserPointBalance.find_by(user: user, workspace: workspace).total_earned).to eq(5)
  end

  it "adds a point per 100 impressions LinkedIn gave the author, and none for estimated ones" do
    create(:calendar_event, workspace: workspace, user: user, status: :published, author_type: "personal",
                            linkedin_metrics: { "impressions" => 250, "members_reached" => 180,
                                                "impressions_source" => "member_analytics" })
    create(:calendar_event, workspace: workspace, user: user, status: :published, author_type: "personal",
                            linkedin_metrics: { "impressions" => 99, "members_reached" => 70,
                                                "impressions_source" => "member_analytics" })
    create(:calendar_event, workspace: workspace, user: user, status: :published, author_type: "organization",
                            linkedin_metrics: { "impressions" => 5000, "impressions_source" => "aggregate_distribution" })
    Points::Reconcile.new(workspace).call

    get path, headers: auth_headers_for(user)

    mine = response.parsed_body["data"].find { |e| e["user"]["id"] == user.id }
    # 1 draft + 3 published posts x 3 + 349 impressions / 100 (joining alone earns nothing)
    expect(mine["score"]).to eq(1 + 9 + 3)
    expect(mine["engagement_breakdown"]).to include("linkedin_impressions" => 349, "linkedin_members_reached" => 250)
    expect(UserPointBalance.find_by(user: user, workspace: workspace).total_earned).to eq(13)
  end

  it "can be limited to one team" do
    team = Team.create!(workspace: workspace, name: "Growth", created_by_id: user.id)
    team.team_memberships.create!(user: teammate)

    get path, params: { team_id: team.id }, headers: auth_headers_for(user)

    expect(response.parsed_body["data"].map { |e| e["user"]["id"] }).to eq([teammate.id])
  end
end
