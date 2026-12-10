# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Each employee's LinkedIn reach in workspace analytics" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:viewer) { member_of(workspace) }
  let(:star) { member_of(workspace) }
  let(:quiet) { member_of(workspace) }
  let!(:star_linkedin) do
    create(:integration, workspace: workspace, user: star, platform_settings: {
             Linkedin::MemberAnalyticsSync::PROFILE => { "impressions" => 8000, "members_reached" => 5000,
                                                         "synced_at" => 2.hours.ago.utc.iso8601 }
           })
  end

  def linkedin_post(user, metrics, author_type: "personal", scheduled_for: 3.days.ago)
    create(:calendar_event, workspace: workspace, user: user, platform: "linkedin", status: :published,
                            author_type: author_type, scheduled_for: scheduled_for, linkedin_metrics: metrics)
  end

  def employees(**params)
    get "/v1/workspaces/#{workspace.slug}/analytics/employees", params: { period: "last_30_days", **params },
                                                                headers: auth_headers_for(viewer)
    expect(response).to have_http_status(:ok)
    response.parsed_body["data"]
  end

  before do
    create(:integration, workspace: workspace, user: quiet, status: :error, platform_settings: {
             Linkedin::MemberAnalyticsSync::PROBLEM => { "message" => "Reconnect LinkedIn", "failed" => true }
           })
    measured = { "impressions_source" => "member_analytics", "analytics_synced_at" => 1.hour.ago.utc.iso8601 }
    linkedin_post(star, { "impressions" => 1500, "members_reached" => 900, "clicks" => 12, "likes" => 30, **measured })
    linkedin_post(star, { "impressions" => 500, "members_reached" => 300, "likes" => 5, **measured })
    # Read through no one's own connection yet: engagement counts, reach does not.
    linkedin_post(star, { "impressions" => 0, "likes" => 2 })
    # A company page post's impressions are the page's total shared out.
    linkedin_post(star, { "impressions" => 4000, "impressions_source" => "aggregate_distribution" }, author_type: "organization")
    linkedin_post(star, { "impressions" => 700, **measured }, scheduled_for: 60.days.ago)
    FollowerSnapshot.create!(integration: star_linkedin, workspace: workspace, platform: "linkedin",
                             snapshot_date: Date.current, follower_count: 1234)
  end

  it "ranks members by the reach LinkedIn gave each of them on personal posts in the period" do
    rows = employees

    expect(rows.map { |row| row["user"]["id"] }.first).to eq(star.id)
    expect(rows.first).to include(
      "connection" => "connected", "posts" => 3, "posts_read" => 2,
      "impressions" => 2000, "members_reached" => 1200, "clicks" => 12, "likes" => 37,
      "profile_impressions_30d" => 8000, "profile_members_reached_30d" => 5000, "followers" => 1234,
      "problem" => nil
    )
    expect(rows.first["last_read_at"]).to be_present
  end

  it "shows who must reconnect and why, and who has not connected" do
    rows = employees.index_by { |row| row["user"]["id"] }

    expect(rows[quiet.id]).to include("connection" => "reconnect", "impressions" => 0,
                                      "problem" => include("message" => "Reconnect LinkedIn", "failed" => true))
    expect(rows[viewer.id]).to include("connection" => "not_connected", "posts" => 0, "followers" => nil)
  end

  it "follows the period" do
    expect(employees(period: "last_90_days").first).to include("impressions" => 2700, "posts" => 4)
  end
end
