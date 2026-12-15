# frozen_string_literal: true

require "rails_helper"

RSpec.describe Amplification::Metrics do
  let(:workspace) { create(:workspace) }
  let(:author) { member_of(workspace) }

  def published(platform, id, metrics)
    column = platform == "linkedin" ? :linkedin_metrics : :post_metrics
    create(:calendar_event, workspace: workspace, user: author, status: :published, platform: platform, external_post_id: id,
                            column => metrics)
  end

  it "copies each network's numbers from the published posts and adds them up" do
    published("linkedin", "urn:li:share:1", { "impressions" => 900, "likes" => 12, "comments" => 3, "shares" => 2 })
    published("twitter", "1800", { "impressions" => 100, "likes" => 4 })
    post = AmplificationPost.create!(workspace: workspace, submitted_by: author, platform: "linkedin", original_post_id: "urn:li:share:1",
                                     live_links: [{ platform: "linkedin", id: "urn:li:share:1", url: "https://linkedin.com/x" },
                                                  { platform: "twitter", id: "1800", url: "https://x.com/a/status/1800" }])

    expect(described_class.new(workspace).call).to eq(1)

    metrics = post.reload.metrics
    expect(metrics).to include("impressions" => 1000, "likes" => 16, "comments" => 3, "shares" => 2)
    expect(metrics.dig("by_network", "twitter")).to eq("impressions" => 100, "likes" => 4, "comments" => 0, "shares" => 0)
    expect(metrics["synced_at"]).to be_present
  end

  it "leaves a post Olli did not publish, and other workspaces, alone" do
    other = create(:workspace)
    create(:calendar_event, workspace: other, user: member_of(other), status: :published, platform: "linkedin",
                            external_post_id: "urn:li:share:7", linkedin_metrics: { "likes" => 50 })
    post = AmplificationPost.create!(workspace: workspace, submitted_by: author, platform: "linkedin", original_post_id: "urn:li:share:7")

    expect(described_class.new(workspace).call).to eq(0)
    expect(post.reload.metrics).to eq({})
  end
end
