# frozen_string_literal: true

require "rails_helper"
require "rake"

RSpec.describe Points::Ledger do
  # Created first, so the ledger has begun before anything in an example happens.
  let!(:workspace) { create(:workspace) }
  let!(:member) { member_of(workspace) }

  def balance(user = member)
    UserPointBalance.find_by(user: user, workspace: workspace)&.total_earned.to_i
  end

  def published_post(at: Time.current, **attributes)
    create(:calendar_event, workspace: workspace, user: member, status: :published, published_at: at, **attributes)
  end

  it "credits a key once, however often it is reported" do
    3.times { described_class.credit(workspace: workspace, user: member, kind: "post_published", points: 3, key: "published:x") }

    expect(PointEntry.where(workspace: workspace).count).to eq(1)
    expect(balance).to eq(3)
  end

  it "keeps keys apart between workspaces" do
    other = create(:workspace)
    described_class.credit(workspace: workspace, user: member, kind: "draft_created", points: 1, key: "draft:1")
    described_class.credit(workspace: other, user: member, kind: "draft_created", points: 1, key: "draft:1")

    expect(PointEntry.count).to eq(2)
  end

  it "credits a new draft as it is saved" do
    create(:draft, workspace: workspace, user: member)

    expect(PointEntry.sole).to have_attributes(kind: "draft_created", points: 1, user_id: member.id)
    expect(balance).to eq(1)
  end

  it "credits a publish once" do
    event = published_post
    2.times { described_class.new.post_published(event) }

    expect(balance).to eq(3)
  end

  it "credits only what LinkedIn engagement gained, and never takes it back" do
    event = published_post(platform: "linkedin", linkedin_metrics: { "likes" => 2, "comments" => 1, "shares" => 0 })
    ledger = described_class.new
    ledger.linkedin_engagement(event)
    expect(balance).to eq(2 + 2)

    event.update!(linkedin_metrics: { "likes" => 1, "comments" => 1, "shares" => 0 })
    ledger.linkedin_engagement(event)
    expect(balance).to eq(4)

    event.update!(linkedin_metrics: { "likes" => 5, "comments" => 1, "shares" => 1 })
    2.times { ledger.linkedin_engagement(event) }
    expect(balance).to eq(4 + 3 + 3)
    expect(PointEntry.where(kind: "engagement_likes").sum(:quantity)).to eq(5)
  end

  it "credits LinkedIn reach per 100 measured impressions across a member's posts, never estimates" do
    measured = ->(n) { { "impressions" => n, "impressions_source" => "member_analytics" } }
    first = published_post(platform: "linkedin", linkedin_metrics: measured.call(150))
    published_post(platform: "linkedin", linkedin_metrics: measured.call(60))
    published_post(platform: "linkedin", author_type: "organization", linkedin_metrics: measured.call(5000))
    published_post(platform: "linkedin", linkedin_metrics: { "impressions" => 900, "impressions_source" => "aggregate_distribution" })
    ledger = described_class.new

    2.times { ledger.linkedin_reach(workspace, member) }
    expect(PointEntry.where(kind: "linkedin_reach")).to contain_exactly(have_attributes(points: 2, quantity: 210))

    first.update!(linkedin_metrics: measured.call(100))
    ledger.linkedin_reach(workspace, member)
    expect(PointEntry.where(kind: "linkedin_reach").sum(:points)).to eq(2)

    first.update!(linkedin_metrics: measured.call(260))
    ledger.linkedin_reach(workspace, member)
    expect(PointEntry.where(kind: "linkedin_reach").pluck(:points, :quantity)).to contain_exactly([2, 210], [1, 110])
  end

  it "credits nothing from before the workspace's ledger began" do
    workspace.update!(points_started_at: 1.hour.from_now)
    event = published_post

    described_class.new.post_published(event)
    create(:draft, workspace: workspace, user: member)

    expect(PointEntry.count).to eq(0)
    described_class.new(backfill: true).post_published(event)
    expect(balance).to eq(3)
  end

  it "pays verified amplification by kind and a self-report once per post" do
    post = AmplificationPost.create!(workspace: workspace, submitted_by: member_of(workspace), platform: "linkedin", original_post_id: "1")
    like = post.amplification_actions.create!(workspace: workspace, user: member, platform: "linkedin", kind: "like",
                                              status: "verified", verified_at: Time.current)
    failed = post.amplification_actions.create!(workspace: workspace, user: member, platform: "linkedin", kind: "repost", status: "failed")
    reports = %w[facebook instagram].map do |platform|
      post.amplification_actions.create!(workspace: workspace, user: member, platform: platform, kind: "share", status: "self_reported")
    end

    [like, failed, *reports].each { |action| described_class.new.amplification(action) }

    expect(PointEntry.pluck(:kind, :points)).to contain_exactly(["amplification_like", 1], ["amplification_self_reported", 1])
    expect(balance).to eq(2)
  end

  describe Points::Reconcile do
    it "credits what the hooks missed, and a dry run changes nothing" do
      event = published_post
      PointEntry.delete_all
      UserPointBalance.delete_all

      dry = described_class.new(workspace).call(dry_run: true)
      expect(dry).to have_attributes(entries: 1, points: 3)
      expect(PointEntry.count).to eq(0)
      expect(balance).to eq(0)

      described_class.new(workspace).call
      described_class.new(workspace).call
      expect(PointEntry.sole.key).to eq("published:#{event.id}")
      expect(balance).to eq(3)
    end

    it "leaves history before the ledger began to an explicit backfill" do
      workspace.update!(points_started_at: 1.day.from_now)
      published_post

      expect(described_class.new(workspace).call).to have_attributes(entries: 0, points: 0)
      expect(described_class.new(workspace, backfill: true).call).to have_attributes(entries: 1, points: 3)
    end
  end

  describe "points:backfill" do
    before do
      Rails.application.load_tasks unless Rake::Task.task_defined?("points:backfill")
    end

    def run(env)
      Rake::Task["points:backfill"].reenable
      stub_const("ENV", ENV.to_h.merge(env))
      expect { Rake::Task["points:backfill"].invoke }.to output.to_stdout
    end

    it "reports only, unless APPLY=1" do
      workspace.update!(points_started_at: 1.day.from_now)
      published_post

      run("WORKSPACE" => workspace.slug)
      expect(PointEntry.count).to eq(0)

      run("WORKSPACE" => workspace.slug, "APPLY" => "1")
      expect(balance).to eq(3)
    end
  end
end
