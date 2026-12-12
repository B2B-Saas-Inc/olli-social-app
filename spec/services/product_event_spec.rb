# frozen_string_literal: true

require "rails_helper"

# Spec 17's events: every one carries workspace_id, role and plan; goal_met
# fires once per goal and period for every kind. Spec 6.3's automation mark and
# 13.2's next action in the Avatar's context.
RSpec.describe ProductEvent do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }

  before { allow(PosthogService).to receive(:capture) }

  describe ".capture" do
    it "adds the workspace, the person's role and the plan" do
      put_on_plan(workspace, "team")

      described_class.capture("goal_created", user: member, workspace: workspace, properties: { kind: "publish_posts" })

      expect(PosthogService).to have_received(:capture).with(
        distinct_id: member.id, event: "goal_created",
        properties: { kind: "publish_posts", workspace_id: workspace.id, role: "member", plan: "Team" }
      )
    end

    it "calls a workspace with no subscription free, and sends nothing without a person" do
      described_class.capture("automation_run", user: admin, workspace: workspace)
      described_class.capture("automation_run", user: nil, workspace: workspace)

      expect(PosthogService).to have_received(:capture).once
      expect(PosthogService).to have_received(:capture).with(hash_including(properties: hash_including(plan: "free", role: "admin")))
    end
  end

  describe "goal_met" do
    let(:cache) { ActiveSupport::Cache::MemoryStore.new }

    before { allow(Rails).to receive(:cache).and_return(cache) }

    def goal(kind, target)
      Goal.create!(workspace: workspace, user: member, kind: kind, target: target, period: "week")
    end

    # Progress as if the person had done `done` of the goal this period.
    def progress(goal, done)
      Goals::Progress.new(goal).tap { |p| allow(p).to receive(:progress).and_return(done) }
    end

    it "fires once per goal and period, for a goal of any kind" do
      met = goal("join_amplifications", 2)
      unmet = goal("publish_posts", 3)

      2.times do
        progress(met, 2).record_met
        progress(unmet, 1).record_met
      end

      expect(PosthogService).to have_received(:capture).with(
        hash_including(event: "goal_met", properties: hash_including(kind: "join_amplifications", period: "week", role: "member"))
      ).once
      expect(PosthogService).to have_received(:capture).once
    end
  end

  describe "the Feed card's automation mark" do
    let(:account) { create(:social_account, workspace: workspace, user: admin) }
    let(:automation) { workspace.automations.create!(name: "Blog to post", created_by: admin, trigger_type: "webhook") }
    let(:item) { workspace.feed_items.create!(source_type: "clip", url: "https://news.example/a", canonical_url: "https://news.example/a", status: "approved") }

    def run!(status, event_ids: [], at: nil)
      automation.runs.create!(workspace: workspace, status: status, feed_item: item, calendar_event_ids: event_ids, scheduled_for: at)
    end

    it "says for when a run scheduled the post, and when it went out once it has" do
      at = 2.days.from_now.change(usec: 0)
      event = create(:calendar_event, workspace: workspace, user: admin, social_account: account, content: "Hi", scheduled_for: at)
      run!("scheduled", event_ids: [event.id], at: at)

      expect(FeedItemSerializer.automation_posts([item])[item.id]).to eq(state: "scheduled", at: at.iso8601)

      posted = 1.hour.ago.change(usec: 0)
      event.update_columns(status: CalendarEvent.statuses[:published], published_at: posted)
      expect(FeedItemSerializer.automation_posts([item])[item.id]).to eq(state: "posted", at: posted.iso8601)
    end

    it "marks a held run, and nothing for a test run" do
      automation.runs.create!(workspace: workspace, status: "scheduled", feed_item: item, test: true)
      expect(FeedItemSerializer.automation_posts([item])).to eq({})

      run!("held")
      expect(FeedItemSerializer.automation_posts([item])[item.id]).to eq(state: "held", at: nil)
    end
  end

  describe "the Avatar's context" do
    it "names the person's top next action" do
      workspace.feed_items.create!(source_type: "clip", url: "https://news.example/b", canonical_url: "https://news.example/b",
                                   status: "pending", submitted_by: member)

      context = Ai::WorkspaceContextEnricher.new(user: admin, workspace: workspace).build_context

      expect(context).to match(/## Next for you\nTop next action: Review one item waiting for approval\. /)
    end
  end
end
