# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Scheduler::Candidates do
  let(:workspace) { create(:workspace, time_zone: "America/Chicago") }
  let(:draft) { create(:draft, workspace: workspace, user: workspace.owner, platform: "linkedin") }
  let(:performance) { { "findings" => [] } }
  # Monday 21 December 2026, 2 AM in Chicago.
  let(:now) { Time.utc(2026, 12, 21, 8) }

  def candidates(taken: []) = described_class.new(draft: draft, performance: performance, taken: taken, now: now).call

  it "offers four working hours a day where there are no posting windows", :aggregate_failures do
    first_day = candidates.first(4)
    expect(first_day.pluck("local")).to eq(["Mon Dec 21, 8:00 AM", "Mon Dec 21, 11:00 AM", "Mon Dec 21, 2:00 PM",
                                            "Mon Dec 21, 5:00 PM"])
    expect(first_day.first).to include("at" => "2026-12-21T14:00:00Z", "weekday" => "monday",
                                       "time_of_day" => "morning", "author_posts_that_day" => 0)
  end

  it "marks holidays" do
    christmas = candidates.select { |c| c["local"].start_with?("Fri Dec 25") }
    expect(christmas.pluck("holiday").uniq).to eq(["Christmas Day"])
  end

  it "uses the posting windows when there are some", :aggregate_failures do
    create(:social_account, workspace: workspace, user: workspace.owner, platform_name: "linkedin")
    workspace.posting_windows.create!(name: "Mornings", start_minute: 540, end_minute: 720, days: [0, 1, 2, 3, 4],
                                      platforms: ["linkedin"], timing_mode: "fixed_times", fixed_times: [570, 660])
    list = candidates
    expect(list.first(2).pluck("local")).to eq(["Mon Dec 21, 9:30 AM", "Mon Dec 21, 11:00 AM"])
    expect(list.pluck("window").uniq).to eq(["Mornings"])
    expect(list.pluck("weekday").uniq).not_to include("saturday", "sunday")
  end

  it "leaves out times near a scheduled post, another draft's time or one taken in this run", :aggregate_failures do
    create(:calendar_event, workspace: workspace, user: workspace.owner, status: :scheduled,
                            scheduled_for: Time.utc(2026, 12, 21, 14, 10))
    create(:draft, workspace: workspace, user: workspace.owner,
                   schedule_suggestion: { "at" => "2026-12-21T17:00:00Z", "reason" => "Midday." })
    list = candidates(taken: [Time.utc(2026, 12, 21, 20)])
    expect(list.pluck("at")).not_to include("2026-12-21T14:00:00Z", "2026-12-21T17:00:00Z", "2026-12-21T20:00:00Z")
    expect(list.find { |c| c["local"].start_with?("Mon Dec 21") }).to include("author_posts_that_day" => 1)
  end

  it "says how the network's posts did on that day and at that time" do
    performance["findings"] = [{ "id" => "linkedin.weekday.monday", "posts" => 6, "lift" => 0.4, "factor" => "weekday" },
                               { "id" => "twitter.weekday.monday", "posts" => 6, "lift" => -0.4 }]
    expect(candidates.first["findings"]).to eq([{ "id" => "linkedin.weekday.monday", "posts" => 6, "lift" => 0.4 }])
  end
end
