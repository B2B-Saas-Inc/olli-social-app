# frozen_string_literal: true

require "rails_helper"

# The dashboard shows each figure against the window of the same length before
# it. Now is 15 June, noon: the last 30 days start on 16 May at midnight, so the
# window before runs from 15 April, noon, to the end of 15 May.
RSpec.describe "Workspace analytics for the period before" do
  include_context "with every module on"
  include ActiveSupport::Testing::TimeHelpers

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:now) { Time.utc(2026, 6, 15, 12) }

  before { travel_to(now) }

  def analytics(path = "analytics", period: "last_30_days", **params)
    get "/v1/workspaces/#{workspace.slug}/#{path}", params: { period: period, **params },
                                                    headers: auth_headers_for(member)
    expect(response).to have_http_status(:ok)
    response.parsed_body["data"]
  end

  def linkedin_post(at, **metrics)
    create(:calendar_event, workspace: workspace, user: member, platform: "linkedin", status: :published,
                            scheduled_for: at, created_at: at, linkedin_metrics: metrics.stringify_keys)
  end

  def ai_request(at)
    AiUsageLog.create!(user: member, workspace: workspace, feature: "compose", model_name: "m",
                       input_tokens: 10, output_tokens: 5, created_at: at)
  end

  describe "the summary the dashboard reads" do
    it "counts posts published in the window before, by the same rules" do
      linkedin_post(Time.utc(2026, 6, 10))
      linkedin_post(Time.utc(2026, 5, 20))
      linkedin_post(Time.utc(2026, 5, 1))
      linkedin_post(Time.utc(2026, 4, 10)) # before both windows
      linkedin_post(Time.utc(2026, 5, 2)).update_columns(imported_at: Time.current) # made outside Olli

      data = analytics

      expect(data.dig("content", "events_published")).to eq(2)
      expect(data.dig("previous_period", "content", "events_published")).to eq(1)
    end

    it "counts AI requests in the window before, which ends where this one starts" do
      [Time.utc(2026, 6, 1), Time.utc(2026, 5, 16), Time.utc(2026, 6, 14)].each { |at| ai_request(at) }
      [Time.utc(2026, 5, 15, 23, 59, 59), Time.utc(2026, 4, 20)].each { |at| ai_request(at) }

      data = analytics
      previous = data["previous_period"]

      expect(data.dig("ai_usage", "total_requests")).to eq(3)
      expect(previous["ai_usage"]).to include("total_requests" => 2, "total_tokens" => 30)
      expect(Time.zone.parse(previous["start_date"])).to eq(Time.utc(2026, 4, 15, 12))
      expect(Time.zone.parse(previous["end_date"])).to be < Time.utc(2026, 5, 16)
    end

    it "gives zeros, not nothing, when the window before had no activity" do
      ai_request(Time.utc(2026, 6, 1))

      previous = analytics["previous_period"]

      expect(previous.dig("content", "events_published")).to eq(0)
      expect(previous.dig("ai_usage", "total_requests")).to eq(0)
    end

    it "leaves out counts of now, which have no history to compare with" do
      expect(analytics["previous_period"].keys).to contain_exactly("start_date", "end_date", "content", "ai_usage")
    end

    it "has no period before all time" do
      expect(analytics(period: "all_time")["previous_period"]).to be_nil
    end

    it "sets the part of this month gone against the same number of days before it" do
      previous = analytics(period: "current_month")["previous_period"]

      # 1 June to 15 June noon is 14.5 days; the window before starts 14.5 days before 1 June.
      expect(Time.zone.parse(previous["start_date"])).to eq(Time.utc(2026, 5, 17, 12))
    end
  end

  describe "the post totals" do
    before do
      linkedin_post(Time.utc(2026, 6, 12), impressions: 300, likes: 10, comments: 2, shares: 1)
      linkedin_post(Time.utc(2026, 5, 5), impressions: 200, likes: 4)
      linkedin_post(Time.utc(2026, 4, 1), impressions: 999, likes: 99) # before both windows
    end

    it "sums impressions and engagement for the posts published in the window before" do
      data = analytics("analytics/posts")

      expect(data).to include("total_impressions" => 300, "total_engagement" => 13)
      expect(data["previous_period"]).to include("total_impressions" => 200, "total_likes" => 4,
                                                 "total_engagement" => 4, "engagement_rate" => 2.0)
    end

    it "narrows the window before to the same network" do
      published_post(create(:social_account, workspace: workspace, user: member, platform_name: "youtube"), "vid",
                     scheduled_for: Time.utc(2026, 5, 6), post_metrics: { "views" => 50 })

      expect(analytics("analytics/posts")["previous_period"]["total_impressions"]).to eq(250)
      expect(analytics("analytics/posts", platform: "youtube")["previous_period"]["total_impressions"]).to eq(50)
    end

    it "gives zeros when nothing was published in the window before" do
      CalendarEvent.where(scheduled_for: ...Time.utc(2026, 5, 16)).delete_all

      expect(analytics("analytics/posts")["previous_period"]).to include("total_impressions" => 0, "total_engagement" => 0,
                                                                         "engagement_rate" => 0.0)
    end

    it "has no period before all time" do
      expect(analytics("analytics/posts", period: "all_time")["previous_period"]).to be_nil
    end
  end
end
