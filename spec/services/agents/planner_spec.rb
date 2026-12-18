# frozen_string_literal: true

require "rails_helper"

# Truncation: RubyPi runs each tool in a thread with its own database connection.
RSpec.describe Agents::Planner, :truncation do
  include ActiveSupport::Testing::TimeHelpers

  let(:workspace) { create(:workspace) }
  let(:author) { workspace.owner }
  let(:input) { { "author_id" => author.id, "week_of" => "2026-12-21", "posts" => 2, "platforms" => ["linkedin"] } }
  let!(:saved_link) do
    FeedItem.create!(workspace: workspace, source_type: "clip", status: "approved", title: "Q4 customer survey results",
                     url: "https://example.com/survey", canonical_url: "https://example.com/survey")
  end
  let!(:campaign) do
    create(:campaign, workspace: workspace, title: "Lisbon office", description: "We open in Lisbon on 8 January.",
                      status: :active, end_date: Date.new(2027, 1, 10))
  end

  around { |example| travel_to(Time.zone.parse("2026-12-21 06:30 UTC")) { example.run } }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    allow(UsageEnforcementService).to receive(:new)
      .and_return(instance_double(UsageEnforcementService, check_ai_request_quota!: true))
    allow(Ai::Jev).to receive(:enabled?).and_return(false)
  end

  def plan(args) = FakeAgentProvider.tool_call(:plan_post, args)

  def idea(overrides = {})
    { "platform" => "linkedin", "goal" => "What the Q4 customer survey told us about onboarding",
      "angle" => "lesson", "reason" => "The survey results came out last week.",
      "source_ids" => ["feed:#{saved_link.id}"] }.merge(overrides)
  end

  def run_planner(*responses)
    allow(RubyPi::LLM).to receive(:model).and_return(FakeAgentProvider.new(*responses),
                                                     FakeAgentProvider.new(provider: :gemini))
    described_class.run(workspace: workspace, user: author, input: input, trigger: "schedule")
  end

  it "plans posts from the material, with the links and campaign they draw on", :aggregate_failures do
    run = run_planner(plan(idea),
                      plan(idea("goal" => "Why we picked Lisbon for our second office", "angle" => "story",
                                "source_ids" => ["campaign:#{campaign.id}"])),
                      FakeAgentProvider.text("Two posts: the survey and Lisbon."))

    expect(run.status).to eq("succeeded")
    expect(run.output["summary"]).to eq("Two posts: the survey and Lisbon.")
    first, second = run.output["ideas"]
    expect(first).to include("platform" => "linkedin", "angle" => "lesson",
                             "sources" => [{ "url" => "https://example.com/survey" }])
    expect(first).not_to have_key("campaign_id")
    expect(second).to include("campaign_id" => campaign.id,
                              "sources" => [{ "text" => "Lisbon office: We open in Lisbon on 8 January." }])
  end

  it "shows the planner the author's recent posts, the campaign and the saved link" do
    create(:calendar_event, workspace: workspace, user: author, status: :published, content: "Our pricing page is new",
                            scheduled_for: 3.days.ago, published_at: 3.days.ago)
    planner = described_class.new(workspace: workspace, user: author, input: input, trigger: "schedule")

    expect(planner.prompt).to include("Our pricing page is new", "[campaign:#{campaign.id}] Lisbon office",
                                      "[feed:#{saved_link.id}] Q4 customer survey results", "author_id #{author.id}")
  end

  it "refuses posts for other networks, ids not in the material, and more posts than asked" do
    run = run_planner(plan(idea("platform" => "twitter")),
                      plan(idea("source_ids" => ["feed:nope"])),
                      plan(idea), plan(idea("goal" => "A second subject about our hiring this month")),
                      plan(idea("goal" => "A third subject that is one too many")),
                      FakeAgentProvider.text("Planned two."))

    expect(run.output["ideas"].pluck("goal")).to eq(["What the Q4 customer survey told us about onboarding",
                                                     "A second subject about our hiring this month"])
  end

  context "with Jev" do
    let(:jev) { FakeJev.new(noul: { "specific" => 0.9, "repeats" => 0.8 }) }

    before do
      allow(Ai::Jev).to receive(:enabled?).and_return(true)
      allow(Ai::Jev::Client).to receive(:new).and_return(jev)
    end

    it "refuses a post on a subject the author has covered, and shows Jev what they covered", :aggregate_failures do
      create(:calendar_event, workspace: workspace, user: author, status: :published,
                              content: "Survey results: onboarding is too slow", scheduled_for: 2.days.ago,
                              published_at: 2.days.ago)
      run = run_planner(plan(idea), FakeAgentProvider.text("Nothing new to plan."))

      expect(run.output["ideas"]).to be_empty
      check = jev.requests.find { |request| request[:questions].map(&:id).include?("repeats") }
      expect(check[:state][:earlier_posts]).to include("Survey results: onboarding is too slow")
    end
  end
end
