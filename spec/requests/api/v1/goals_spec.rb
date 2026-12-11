# frozen_string_literal: true

require "rails_helper"

# Goals, weekly streaks and next actions (spec 9, 10, 12.4, 18.1 phase 4).
RSpec.describe "Goals", :aggregate_failures, type: :request do
  include_context "with every module on"
  include ActiveSupport::Testing::TimeHelpers

  # On Team, whose plan includes API keys.
  let(:workspace) { create(:workspace, time_zone: "America/New_York").tap { |ws| put_on_plan(ws, "team") } }
  # Thursday Dec 10, 2026, noon in New York.
  let(:now) { Time.find_zone("America/New_York").local(2026, 12, 10, 12) }
  let(:me) { member_of(workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/me" }

  def json = response.parsed_body

  before { travel_to(now) }

  def published(user, at, **attributes)
    create(:calendar_event, workspace: workspace, user: user, status: :published, published_at: at, scheduled_for: at, **attributes)
  end

  def goal!(user, kind: "publish_posts", target: 2, period: "week")
    Goal.create!(workspace: workspace, user: user, kind: kind, target: target, period: period)
  end

  def request_from(user, submitted_at: 1.hour.ago)
    AmplificationPost.create!(workspace: workspace, submitted_by: user, platform: "linkedin",
                              original_post_id: "urn:li:share:#{SecureRandom.hex(4)}", created_at: submitted_at)
  end

  describe "who can see them" do
    it "lets only the person read and change their goals, not another member, an admin or another person's API key" do
      mine = goal!(me)
      post "#{base}/goals", params: { goal: { kind: "join_amplifications", target: 1, period: "week" } }, headers: auth_headers_for(admin)
      expect(response).to have_http_status(:created)

      get "#{base}/goals", headers: auth_headers_for(me)
      expect(json["data"].pluck("id")).to eq([mine.id])

      [auth_headers_for(admin), auth_headers_for(member_of(workspace)),
       { "X-API-Key" => ApiKey.generate_for(admin, name: "Admin key")[:token] }].each do |headers|
        get "#{base}/goals", headers: headers
        expect(json["data"].pluck("id")).not_to include(mine.id)
        patch "#{base}/goals/#{mine.id}", params: { goal: { target: 9 } }, headers: headers
        expect(response).to have_http_status(:not_found)
        delete "#{base}/goals/#{mine.id}", headers: headers
        expect(response).to have_http_status(:not_found)
      end
      expect(mine.reload).to have_attributes(target: 2, archived_at: nil)

      get "#{base}/goals", headers: { "X-API-Key" => ApiKey.generate_for(me, name: "My key")[:token] }
      expect(json["data"].pluck("id")).to eq([mine.id])
    end

    it "gives each person their own streak and next actions" do
      published(me, 1.day.ago)

      get "#{base}/streak", headers: auth_headers_for(me)
      expect(json.dig("data", "attributes", "current_weeks")).to eq(1)
      get "#{base}/streak", headers: auth_headers_for(admin)
      expect(json.dig("data", "attributes", "current_weeks")).to eq(0)
    end

    it "is hidden while the goals module is off, and refused to someone outside the workspace" do
      FeatureFlagOverride.create!(workspace_id: workspace.id, flag_name: "goals", enabled: false)
      %w[goals streak next_actions dashboard].each do |path|
        get "#{base}/#{path}", headers: auth_headers_for(me)
        expect(response).to have_http_status(:not_found)
      end
      FeatureFlagOverride.where(workspace_id: workspace.id).delete_all

      get "#{base}/goals", headers: auth_headers_for(create(:user))
      expect(response).to have_http_status(:forbidden).or have_http_status(:not_found)
    end
  end

  describe "progress" do
    it "counts the person's posts, joins and impressions in the period, with what counted and the days left" do
      goal!(me)
      goal!(me, kind: "join_amplifications", target: 1)
      goal!(me, kind: "reach_impressions", target: 250, period: "month")
      published(me, now.change(day: 8, hour: 9), post_metrics: { "impressions" => 61 }, platform: "twitter")
      published(me, now.change(day: 9, hour: 9), linkedin_metrics: { "impressions" => 48 })
      published(me, now.change(day: 1, hour: 9), linkedin_metrics: { "impressions" => 38 })
      published(admin, now.change(day: 9, hour: 10), linkedin_metrics: { "impressions" => 900 })
      request_from(admin)

      get "#{base}/goals", headers: auth_headers_for(me)

      publish, join, reach = json["data"].pluck("attributes")
      expect(publish).to include("sentence" => "Publish 2 posts a week", "progress" => 2, "met" => true, "days_left" => 3,
                                 "detail" => "Dec 8 and Dec 9 counted. The week ends Sunday.")
      expect(join).to include("sentence" => "Join 1 amplification a week", "progress" => 0, "met" => false,
                              "hint" => "One request is open now.")
      expect(reach).to include("sentence" => "Reach 250 impressions in December", "progress" => 147, "days_left" => 21,
                               "detail" => "61, 48 and 38 so far, from three posts.")
    end

    it "follows the workspace's time zone for weeks" do
      goal!(me, target: 1)
      # Sunday 23:30 in New York is Monday in UTC: it belongs to last week.
      published(me, Time.find_zone("America/New_York").local(2026, 12, 6, 23, 30))

      get "#{base}/goals", headers: auth_headers_for(me)
      expect(json.dig("data", 0, "attributes", "progress")).to eq(0)

      published(me, Time.find_zone("America/New_York").local(2026, 12, 7, 0, 30))
      get "#{base}/goals", headers: auth_headers_for(me)
      expect(json.dig("data", 0, "attributes")).to include("progress" => 1, "met" => true)
      expect(json.dig("data", 0, "attributes", "period_starts_at")).to eq("2026-12-07T00:00:00-05:00")
    end

    it "leaves out posts an automation made in the person's name" do
      goal!(me, target: 1)
      event = published(me, 1.hour.ago)
      automation = workspace.automations.create!(name: "Auto", trigger_type: "webhook", created_by: me)
      automation.runs.create!(workspace: workspace, status: "scheduled", calendar_event_ids: [event.id])

      get "#{base}/goals", headers: auth_headers_for(me)
      expect(json.dig("data", 0, "attributes", "progress")).to eq(0)
    end

    it "checks the kind, target and period, and keeps impressions goals monthly" do
      post "#{base}/goals", params: { goal: { kind: "reach_impressions", target: 100, period: "week" } }, headers: auth_headers_for(me)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "message")).to eq("Period must be month for an impressions goal")

      post "#{base}/goals", params: { goal: { kind: "publish_posts", target: 0, period: "week" } }, headers: auth_headers_for(me)
      expect(response).to have_http_status(:unprocessable_content)

      post "#{base}/goals", params: { goal: { kind: "publish_posts", target: 3, period: "month" } }, headers: auth_headers_for(me)
      id = json.dig("data", "id")
      patch "#{base}/goals/#{id}", params: { goal: { target: 4 } }, headers: auth_headers_for(me)
      expect(json.dig("data", "attributes", "sentence")).to eq("Publish 4 posts a month")
      delete "#{base}/goals/#{id}", headers: auth_headers_for(me)
      expect(response).to have_http_status(:no_content)
      expect(Goal.find(id).archived_at).to be_present
    end
  end

  describe "points" do
    it "is recorded after the post is live, in a job, so publishing never waits on it" do
      event = published(me, 1.minute.ago)
      expect { Social::Publisher.new(event).send(:after_success) }.to have_enqueued_job(Goals::PublishedJob).with(event.id)
    end

    it "writes no point entries when a goal is met" do
      goal!(me, target: 1)
      event = published(me, 1.minute.ago)

      expect { Goals::Published.call(event) }.not_to change(PointEntry, :count)
      get "#{base}/goals", headers: auth_headers_for(me)
      expect(json.dig("data", 0, "attributes", "met")).to be(true)
      expect(PointEntry.where(user: me).where("kind LIKE ?", "%goal%")).to be_empty
    end
  end

  describe "the weekly streak" do
    def strip
      get "#{base}/streak", headers: auth_headers_for(me)
      json.dig("data", "attributes")
    end

    it "counts weeks in a row with a post, and builds itself from earlier posts" do
      published(me, now - 14.days)
      published(me, now - 7.days)

      streak = strip
      expect(streak).to include("current_weeks" => 2, "longest_weeks" => 2, "this_week_counted" => false,
                                "week_ends_at" => "2026-12-13T23:59:59-05:00")
      expect(streak["weeks"].size).to eq(12)
      expect(streak["weeks"].last(3).pluck("posted")).to eq([true, true, false])
      expect(streak["weeks"].first["starts_on"]).to eq("2026-09-21")
      expect(streak["helper"]).to eq("A week counts when at least one of your posts publishes. Publish one by Sunday, Dec 13 to make it 3.")

      Goals::PublishedJob.perform_now(published(me, 1.minute.ago).id)
      expect(strip).to include("current_weeks" => 3, "this_week_counted" => true)
    end

    it "does not break over a weekend, and ends only once a week closes with no post" do
      published(me, Time.find_zone("America/New_York").local(2026, 12, 4, 9)) # Friday of last week
      expect(strip["current_weeks"]).to eq(1)

      monday_after = Time.find_zone("America/New_York").local(2026, 12, 21, 0, 15)
      travel_to(monday_after)
      Goals::WeeklyStreakJob.perform_now(at: monday_after)
      expect(UserStreak.find_by(user: me, workspace: workspace).current_weeks).to eq(0)
    end

    it "ends streaks at the start of Monday in each workspace's own time zone" do
      published(me, now - 7.days)
      strip
      record = UserStreak.find_by(user: me, workspace: workspace)
      record.update!(last_active_week: Date.new(2026, 11, 23), current_weeks: 4)

      # 00:15 on Monday in London is still Sunday evening in New York.
      london_monday = Time.find_zone("Europe/London").local(2026, 12, 14, 0, 15)
      Goals::WeeklyStreakJob.perform_now(at: london_monday)
      expect(record.reload.current_weeks).to eq(4)

      new_york_monday = Time.find_zone("America/New_York").local(2026, 12, 14, 0, 15)
      Goals::WeeklyStreakJob.perform_now(at: new_york_monday)
      expect(record.reload.current_weeks).to eq(0)
    end
  end

  describe "next actions" do
    it "puts what waits on the person first, then what has a date, then habits, at most three" do
      published(me, now - 7.days)
      request_from(admin, submitted_at: 2.days.ago)
      create(:draft, workspace: workspace, user: me)

      travel_to(now.change(day: 11)) # Friday: two days left this week
      get "#{base}/next_actions", headers: auth_headers_for(me)
      ids = json["data"].pluck("id")
      expect(ids).to eq(%w[join_request streak_at_risk schedule_draft])
      first = json.dig("data", 0, "attributes")
      expect(first).to include("title" => "Join the open amplification request", "cta_label" => "Join",
                               "points_hint" => "Up to +3 points")
      expect(first["target"]).to include("page" => "amplification")
    end

    it "gives admins the workspace's chores" do
      admin
      workspace.campaigns.create!(title: "Find the Growth Constraint First", status: :active, creator: admin)

      get "#{base}/next_actions", headers: auth_headers_for(admin)
      expect(json["data"].pluck("id")).to eq(%w[second_campaign invite])
      expect(json.dig("data", 0, "attributes", "reason")).to eq(
        "Find the Growth Constraint First is the only campaign, so every prompt comes from one brief."
      )
    end
  end

  describe "the dashboard" do
    def approved_item(url, **attributes)
      workspace.feed_items.create!(source_type: "clip", url: url, canonical_url: url, title: url, status: "approved", **attributes)
    end

    it "returns needs attention, the first next action, the streak, goals, items ready to share and the last 30 days" do
      goal!(me)
      create(:draft, workspace: workspace, user: me)
      published(me, 1.day.ago)
      create(:calendar_event, workspace: workspace, user: me, status: :failed, publish_error: "X refused it")
      request_from(admin)
      pinned = approved_item("https://example.com/a", approved_at: 1.day.ago, pinned_at: 1.hour.ago)
      used = approved_item("https://example.com/b", approved_at: 1.hour.ago)
      workspace.automations.create!(name: "A", trigger_type: "webhook").runs.create!(workspace: workspace, status: "scheduled", feed_item: used)

      get "#{base}/dashboard", headers: auth_headers_for(me)

      data = json.dig("data", "attributes")
      expect(data.dig("needs_attention", "failed_posts").sole).to include("error" => "X refused it")
      expect(data.dig("needs_attention", "drafts", "count")).to eq(1)
      expect(data.dig("needs_attention", "open_requests").size).to eq(1)
      expect(data.dig("next_action", "id")).to eq("join_request")
      expect(data.dig("streak", "current_weeks")).to eq(1)
      expect(data["goals"].sole).to include("sentence" => "Publish 2 posts a week", "progress" => 1)
      expect(data["ready_to_share"].pluck("id")).to eq([pinned.id])
      expect(data["last_30_days"]).to include("content_published" => 1,
                                              "active_members" => workspace.workspace_memberships.active_members.count)
    end
  end
end
