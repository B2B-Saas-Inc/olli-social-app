# frozen_string_literal: true

require "rails_helper"

RSpec.describe PostMetrics::Performance do
  include ActiveSupport::Testing::TimeHelpers

  let(:workspace) { create(:workspace) }

  def finding(result, id) = result["findings"].find { |f| f["id"] == id }

  it "compares groups of posts with the network's usual post", :aggregate_failures do
    published_with_numbers(workspace, count: 6, likes: 30, content: "What do you think?")
    published_with_numbers(workspace, count: 6, likes: 10, content: "We shipped it.")

    result = described_class.new(workspace).call

    expect(result["networks"]).to eq([{ "network" => "linkedin", "posts" => 12, "median_engagement" => 20.0,
                                        "enough_for_findings" => true }])
    expect(finding(result, "linkedin.question.ends_with_question"))
      .to include("posts" => 6, "median_engagement" => 30, "network_median_engagement" => 20.0, "lift" => 0.5)
    expect(finding(result, "linkedin.question.no_closing_question")).to include("lift" => -0.5)
    expect(result["posts"].first).to include("rank" => "best", "engagement" => 30, "text" => "What do you think?")
  end

  it "leaves out posts whose numbers were never read" do
    published_with_numbers(workspace, count: 10)
    create(:calendar_event, workspace: workspace, user: workspace.owner, status: :published, published_at: 1.day.ago,
                            content: "No numbers yet.")
    expect(described_class.new(workspace).call["networks"].sole["posts"]).to eq(10)
  end

  it "finds nothing on a network with too few posts", :aggregate_failures do
    published_with_numbers(workspace, count: 9)
    result = described_class.new(workspace).call
    expect(result["findings"]).to be_empty
    expect(result["networks"].sole["enough_for_findings"]).to be(false)
  end

  it "groups posts by the workspace's own clock" do
    workspace.update!(time_zone: "America/Chicago")
    [Time.utc(2026, 12, 15, 3), Time.utc(2026, 12, 15, 15)].each_with_index do |base, i|
      6.times do |n|
        at = base - (n * 7).days
        create(:calendar_event, workspace: workspace, user: workspace.owner, status: :published, published_at: at,
                                scheduled_for: at, content: "Post #{i}-#{n}.",
                                linkedin_metrics: { "likes" => i.zero? ? 30 : 10, "comments" => 0, "shares" => 0 })
      end
    end
    travel_to(Time.utc(2026, 12, 16)) do
      expect(described_class.new(workspace).call["findings"].pluck("id"))
        .to include("linkedin.weekday.monday", "linkedin.time_of_day.evening", "linkedin.time_of_day.morning")
    end
  end

  it "names an author's group", :aggregate_failures do
    other = member_of(workspace)
    published_with_numbers(workspace, count: 6, likes: 40)
    published_with_numbers(workspace, user: other, count: 6, likes: 10)

    mine = finding(described_class.new(workspace).call, "linkedin.author.#{workspace.owner.id}")
    expect(mine).to include("author" => workspace.owner.full_name, "lift" => 0.6)
  end
end
