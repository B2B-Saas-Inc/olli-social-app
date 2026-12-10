# frozen_string_literal: true

require "rails_helper"

RSpec.describe Linkedin::MemberAnalyticsSync do
  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:employee) { member_of(workspace) }
  # The primary connection: it has the company page.
  let!(:primary) do
    create(:integration, workspace: workspace, user: admin, access_token: "token-admin",
                         platform_settings: { "selected_organization_id" => "99" })
  end
  let!(:personal) { create(:integration, workspace: workspace, user: employee, access_token: "token-employee") }
  let(:analytics_url) { %r{\Ahttps://api\.linkedin\.com/rest/memberCreatorPostAnalytics\?} }
  # What LinkedIn gives each member: impressions of their own posts only.
  let(:impressions) { { "token-admin" => { "1" => 500 }, "token-employee" => { "2" => 1200, "3" => 40 } } }

  def linkedin_post(user, urn, integration: nil, author_type: "personal", **attributes)
    create(:calendar_event, workspace: workspace, user: user, integration: integration, platform: "linkedin",
                            status: :published, author_type: author_type, linkedin_post_id: urn,
                            scheduled_for: 2.days.ago, **attributes)
  end

  def bearer(token)
    { headers: { "Authorization" => "Bearer #{token}" } }
  end

  def sync
    described_class.new(workspace).call
  end

  before do
    allow(Rails.application.config.circuit_breakers[:linkedin]).to receive(:call).and_yield
    allow_any_instance_of(described_class).to receive(:sleep) # rubocop:disable RSpec/AnyInstance
    allow(Rails.error).to receive(:report).and_call_original

    stub_request(:get, analytics_url).to_return do |request|
      token = request.headers["Authorization"].delete_prefix("Bearer ")
      post_id = request.uri.query[/entity=\((?:share|ugc):urn:li:(?:share|ugcPost):(\d+)\)/, 1]
      count = post_id ? impressions.fetch(token, {})[post_id] : 9_000
      # Asked about someone else's post, LinkedIn has nothing to give.
      count = count&.then { |n| request.uri.query.include?("MEMBERS_REACHED") ? n / 2 : n }
      { status: 200, body: { elements: count ? [{ count: count, metricType: "IMPRESSION" }] : [] }.to_json }
    end
  end

  it "reads each employee's posts through that employee's own connection" do
    admin_post = linkedin_post(admin, "urn:li:share:1", integration: primary)
    employee_post = linkedin_post(employee, "urn:li:share:2", integration: personal)

    expect(sync).to have_attributes(synced: 2, failed: 0)

    expect(admin_post.reload.linkedin_metrics)
      .to include("impressions" => 500, "members_reached" => 250, "impressions_source" => "member_analytics")
    expect(employee_post.reload.linkedin_metrics).to include("impressions" => 1200, "members_reached" => 600)
    expect(a_request(:get, /share:2\)/).with(**bearer("token-employee"))).to have_been_made.times(3)
    expect(a_request(:get, /share:2\)/).with(**bearer("token-admin"))).not_to have_been_made
  end

  it "credits a point per 100 impressions to the author's points, once" do
    linkedin_post(employee, "urn:li:share:2", integration: personal)
    linkedin_post(employee, "urn:li:share:3", integration: personal)

    sync
    workspace.calendar_events.update_all("linkedin_metrics = linkedin_metrics - 'analytics_synced_at'")
    sync

    balance = UserPointBalance.find_by(user: employee, workspace: workspace)
    # 1,200 + 40 impressions: the small post still counts toward the next point.
    expect(balance.total_earned).to eq(12)
    expect(PointEntry.where(user: employee, kind: "linkedin_reach").sum(:quantity)).to eq(1240)
  end

  it "reads an employee's older posts that are not tied to a connection" do
    legacy = linkedin_post(employee, "urn:li:share:3")

    sync

    expect(legacy.reload.linkedin_metrics).to include("impressions" => 40)
    expect(a_request(:get, /share:3\)/).with(**bearer("token-employee"))).to have_been_made.times(3)
  end

  it "leaves company page posts to the page's aggregate" do
    page_post = linkedin_post(admin, "urn:li:share:4", integration: primary, author_type: "organization")

    sync

    expect(a_request(:get, /share:4\)/)).not_to have_been_made
    expect(page_post.reload.linkedin_metrics).to be_blank
  end

  it "keeps the likes and comments the LinkedIn sync wrote" do
    employee_post = linkedin_post(employee, "urn:li:share:2", integration: personal,
                                                              linkedin_metrics: { "likes" => 8, "comments" => 2, "synced_at" => "x" })

    sync

    expect(employee_post.reload.linkedin_metrics).to include("likes" => 8, "comments" => 2, "synced_at" => "x",
                                                             "impressions" => 1200)
  end

  it "keeps each member's profile-wide numbers for the last 30 days" do
    sync

    expect(personal.reload.platform_settings[described_class::PROFILE])
      .to include("impressions" => 9_000, "members_reached" => 4_500, "days" => 30)
  end

  it "does not read a post again within FRESH_FOR, and reads the least recently read first" do
    fresh = linkedin_post(employee, "urn:li:share:2", integration: personal,
                                                      linkedin_metrics: { "analytics_synced_at" => 1.hour.ago.utc.iso8601 })
    stub_const("#{described_class}::MAX_POSTS", 1)
    stale = linkedin_post(employee, "urn:li:share:3", integration: personal,
                                                      linkedin_metrics: { "analytics_synced_at" => 2.days.ago.utc.iso8601 })
    never = linkedin_post(employee, "urn:li:share:5", integration: personal, scheduled_for: 80.days.ago)

    sync

    expect(never.reload.linkedin_metrics).to have_key("analytics_synced_at")
    expect(stale.reload.linkedin_metrics["analytics_synced_at"]).to be < 1.day.ago.utc.iso8601
    expect(fresh.reload.linkedin_metrics).not_to have_key("impressions")
  end

  it "leaves posts older than LOOKBACK alone" do
    old = linkedin_post(employee, "urn:li:share:2", integration: personal, scheduled_for: 120.days.ago)

    sync

    expect(old.reload.linkedin_metrics).to be_blank
  end

  describe "when a connection fails" do
    let(:employee_post) { linkedin_post(employee, "urn:li:share:2", integration: personal) }

    before { linkedin_post(admin, "urn:li:share:1", integration: primary) }

    it "stops that connection at LinkedIn's rate limit, says so, and reads the others" do
      employee_post
      stub_request(:get, analytics_url).with(**bearer("token-employee")).to_return(status: 429)

      expect(sync).to have_attributes(synced: 1, failed: 1)

      expect(personal.reload.platform_settings[described_class::PROBLEM])
        .to include("failed" => false, "message" => a_string_including("rate limit"))
      expect(primary.reload.platform_settings).not_to have_key(described_class::PROBLEM)
      expect(Rails.error).not_to have_received(:report)
    end

    it "keeps LinkedIn's reason when it refuses the analytics permission, without reporting it" do
      employee_post
      stub_request(:get, analytics_url).with(**bearer("token-employee"))
                                       .to_return(status: 403, body: { message: "Not enough permissions" }.to_json)

      sync

      expect(personal.reload.platform_settings[described_class::PROBLEM])
        .to include("failed" => true,
                    "message" => "Not enough permissions (HTTP 403) Reconnect LinkedIn to grant the post analytics permission.")
      expect(Rails.error).not_to have_received(:report)
    end

    it "asks for a reconnect when LinkedIn has signed the connection out" do
      employee_post
      # A refresh that LinkedIn turns down mid-run raises this from the client.
      allow(Linkedin::MemberAnalyticsService).to receive(:new).and_wrap_original do |original, integration|
        original.call(integration).tap do |service|
          allow(service).to receive(:post_totals).and_raise(Linkedin::ReconnectRequiredError) if integration == personal
        end
      end

      sync

      expect(personal.reload.platform_settings[described_class::PROBLEM]["message"]).to include("Reconnect LinkedIn")
    end

    it "reports errors that are not LinkedIn's answer" do
      employee_post
      stub_request(:get, analytics_url).with(**bearer("token-employee")).to_return(status: 500)

      sync

      expect(Rails.error).to have_received(:report)
        .with(an_instance_of(Faraday::ServerError), handled: true,
                                                    context: hash_including(sync_stage: "member_analytics",
                                                                            integration_id: personal.id))
        .once
    end

    it "stops the run while LinkedIn's circuit breaker is open, without reporting each connection" do
      employee_post
      allow(Rails.application.config.circuit_breakers[:linkedin]).to receive(:call)
        .and_raise(CircuitBreaker::CircuitOpenError)

      expect(sync).to have_attributes(synced: 0, failed: 1)
      expect(Rails.error).not_to have_received(:report)
    end

    it "marks a post deleted on LinkedIn as read and goes on" do
      deleted = linkedin_post(employee, "urn:li:share:7", integration: personal, scheduled_for: 1.day.ago)
      employee_post
      stub_request(:get, /share:7\)/).to_return(status: 404)

      sync

      expect(deleted.reload.linkedin_metrics).to have_key("analytics_synced_at")
      expect(employee_post.reload.linkedin_metrics).to include("impressions" => 1200)
    end

    it "forgets the problem after a clean read, keeping other settings" do
      employee_post
      personal.update!(platform_settings: { "keep" => 1, described_class::PROBLEM => { "message" => "old" } })

      sync

      expect(personal.reload.platform_settings).to include("keep" => 1)
      expect(personal.platform_settings).not_to have_key(described_class::PROBLEM)
    end
  end
end
