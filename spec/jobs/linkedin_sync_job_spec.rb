# frozen_string_literal: true

require "rails_helper"

RSpec.describe LinkedinSyncJob do
  let(:settings) { { "linkedin_user_id" => "abc123" } }
  let(:integration) { create(:integration, platform_settings: settings) }
  let(:workspace) { integration.workspace }
  let(:job) { described_class.new }
  let(:social_actions_url) { %r{\Ahttps://api\.linkedin\.com/rest/socialActions/} }
  let(:analytics_url) { %r{\Ahttps://api\.linkedin\.com/rest/memberCreatorPostAnalytics} }
  let(:metrics) { { likesSummary: { totalLikes: 3 } }.to_json }
  let!(:events) do
    (1..7).map do |n|
      create(:calendar_event, workspace: workspace, user: integration.user, status: :published,
                              author_type: "personal", linkedin_post_id: "urn:li:share:#{n}",
                              scheduled_for: n.days.ago)
    end
  end

  before do
    # Importing posts is the sync service's job and has its own failures.
    allow(Linkedin::SyncService).to receive(:new)
      .and_return(instance_double(Linkedin::SyncService, sync!: true))
    allow(job).to receive(:sleep)
    allow(Rails.error).to receive(:report).and_call_original
    # The breaker is shared by the whole process; keep it out of these failures.
    allow(Rails.application.config.circuit_breakers[:linkedin]).to receive(:call).and_yield
    stub_request(:get, social_actions_url).to_return(status: 200, body: metrics)
    stub_request(:get, analytics_url).to_return(status: 200, body: { elements: [] }.to_json)
  end

  def expect_report(error_class, **context)
    expect(Rails.error).to have_received(:report).with(
      an_instance_of(error_class),
      handled: true,
      context: hash_including(
        user_id: integration.user_id,
        feature: "linkedin_sync",
        workspace_id: workspace.id,
        integration_id: integration.id,
        **context
      )
    ).once
  end

  it "sends one report for posts whose metrics fail for the same reason" do
    stub_request(:get, social_actions_url).to_return(status: 400)

    job.perform(workspace.id)

    expect(Rails.error).to have_received(:report).once
    expect_report(Faraday::BadRequestError, sync_stage: "post_metrics", failed_posts: 7)
  end

  it "names up to five of the failed posts" do
    stub_request(:get, social_actions_url).to_return(status: 400)
    reported = nil
    allow(Rails.error).to receive(:report) { |_, **options| reported = options[:context] }

    job.perform(workspace.id)

    expect(reported[:post_ids].size).to eq(5)
    expect(events.map(&:linkedin_post_id)).to include(*reported[:post_ids])
  end

  it "sends a separate report for each kind of error" do
    stub_request(:get, social_actions_url).to_return(status: 400)
    stub_request(:get, /socialActions.*share(%3A|:)[12]\z/).to_return(status: 500)

    job.perform(workspace.id)

    expect(Rails.error).to have_received(:report).twice
    expect_report(Faraday::BadRequestError, sync_stage: "post_metrics", failed_posts: 5)
    expect_report(Faraday::ServerError, sync_stage: "post_metrics", failed_posts: 2)
  end

  # LinkedIn gives post analytics to the post's author only: asked through the
  # primary connection about anyone else's post, it has nothing to give.
  it "leaves personal post impressions to each author's own connection" do
    events.first.update!(linkedin_metrics: { "impressions" => 900, "members_reached" => 600,
                                             "impressions_source" => "member_analytics" })

    expect { job.perform(workspace.id) }.to have_enqueued_job(LinkedinMemberAnalyticsJob).with(workspace.id)

    expect(a_request(:get, analytics_url)).not_to have_been_made
    expect(events.first.reload.linkedin_metrics)
      .to include("likes" => 3, "impressions" => 900, "members_reached" => 600, "impressions_source" => "member_analytics")
    expect(events.last.reload.linkedin_metrics).not_to have_key("impressions")
  end

  it "queues the member analytics read once, not again on a retry" do
    allow(job).to receive(:executions).and_return(2)

    expect { job.perform(workspace.id) }.not_to have_enqueued_job(LinkedinMemberAnalyticsJob)
  end

  it "sends one report for posts that cannot be saved" do
    # A row that no longer passes validation makes update! raise.
    events.each { |event| event.update_columns(title: "") }

    job.perform(workspace.id)

    expect(Rails.error).to have_received(:report).once
    expect_report(ActiveRecord::RecordInvalid, sync_stage: "post_metrics", failed_posts: 7)
  end

  it "does not report posts that are gone from LinkedIn" do
    stub_request(:get, social_actions_url).to_return(status: 404)

    job.perform(workspace.id)

    expect(Rails.error).not_to have_received(:report)
  end

  it "reports nothing when every post syncs" do
    job.perform(workspace.id)

    expect(Rails.error).not_to have_received(:report)
  end
end
