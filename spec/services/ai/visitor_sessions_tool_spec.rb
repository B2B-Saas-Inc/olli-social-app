# frozen_string_literal: true

require "rails_helper"

# The avatar's get_visitor_sessions tool is defined twice: in the registry the
# chat uses, and in the older AvatarTools dispatcher.
RSpec.shared_examples "the avatar visitor session list" do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let!(:session) { visitor("visitor-1", seen: 1.hour.ago, first_seen: 2.days.ago) }

  def visitor(visitor_id, seen:, first_seen: seen)
    VisitorSession.create!(workspace: workspace, visitor_id: visitor_id, company: "Analytical Engines",
                           email: "#{visitor_id}@example.com", referrer_source: "linkedin", page_view_count: 3,
                           first_seen_at: first_seen, last_seen_at: seen, created_at: first_seen).reload
  end

  def listed(input = {})
    call_tool(input).fetch(:sessions).pluck(:visitor_id)
  end

  it "returns the workspace's sessions without email or IP address" do
    expect(call_tool({})).to eq(
      total: 1,
      sessions: [{ id: session.id, visitor_id: "visitor-1", company: "Analytical Engines",
                   referrer_source: "linkedin", page_view_count: 3, first_seen_at: session.first_seen_at,
                   last_seen_at: session.last_seen_at, created_at: session.created_at }]
    )
  end

  it "covers the last 7 days of visits, including returning visitors first seen earlier" do
    visitor("returning", seen: 2.hours.ago, first_seen: 30.days.ago)
    visitor("lapsed", seen: 8.days.ago)

    expect(listed).to eq(%w[visitor-1 returning])
  end

  it "lists the most recently seen visitors first, and keeps them when the limit cuts the list" do
    visitor("returning", seen: 1.minute.ago, first_seen: 30.days.ago)

    expect(listed).to eq(%w[returning visitor-1])
    expect(listed(limit: 1)).to eq(%w[returning])
  end

  it "applies since to when the visitor was last seen" do
    visitor("returning", seen: Time.utc(2026, 3, 10, 12), first_seen: Time.utc(2026, 1, 1))
    visitor("lapsed", seen: Time.utc(2026, 3, 9, 23, 59))

    expect(listed(since: "2026-03-10")).to eq(%w[visitor-1 returning])
    expect(listed(since: "2026-03-10T12:00:01Z")).to eq(%w[visitor-1])
    expect(listed(since: "2026-03-10T14:00:00+02:00")).to eq(%w[visitor-1 returning])
  end

  it "uses the 7 day default when since is blank" do
    visitor("lapsed", seen: 8.days.ago)

    expect(listed(since: "")).to eq(%w[visitor-1])
    expect(listed(since: nil)).to eq(%w[visitor-1])
  end

  ["garbage", "yesterday", "infinity", "07/01/2026", "2026-02-30", "2026-03-10T25:00:00Z", "999999-01-01",
   "2026-03-10\u0000", 20_260_310, ["2026-03-10"], { "gte" => "2026-03-10" }].each do |value|
    it "reports since=#{value.inspect} as a tool error that says what to send" do
      expect(tool_error(since: value)).to end_with(VisitorSession::UNREADABLE_SINCE)
    end
  end
end

RSpec.describe Ai::AvatarToolRegistry, "#get_visitor_sessions" do
  it_behaves_like "the avatar visitor session list" do
    include_context "with every module on"

    before { put_on_plan(workspace, "team") }

    let(:registry) { described_class.registry_for(user: user, workspace: workspace) }

    def call_tool(input)
      registry.find(:get_visitor_sessions).call(input)
    end

    # The chat runs tools through ruby-pi's executor, which turns a raise into a failed result.
    def tool_error(input)
      executor = RubyPi::Tools::Executor.new(registry, mode: :sequential)
      outcome = executor.execute([{ name: "get_visitor_sessions", arguments: input }]).first
      expect(outcome).not_to be_success
      outcome.error
    end
  end

  # As VisitorSessionsController: the Team plan's pixel_tracking and the prospecting module.
  context "with the gates the endpoint applies" do
    include_context "with every module on"

    let(:user) { create(:user) }
    let(:workspace) { create(:workspace, owner: user) }

    def call_tool
      described_class.registry_for(user: user, workspace: workspace).find(:get_visitor_sessions).call({})
    end

    it "refuses on the Free plan with the endpoint's upgrade message" do
      expect(call_tool).to include(success: false, code: "feature_not_available", upgrade_url: "/billing",
                                   error: "Pixel tracking requires a Team or Custom plan.")
    end

    it "is closed while the prospecting module is off" do
      put_on_plan(workspace, "team")
      allow(FeatureFlagService).to receive(:evaluate).and_return({})

      expect(call_tool).to include(success: false, code: "module_disabled")
    end

    it "lists sessions on the Team plan" do
      put_on_plan(workspace, "team")

      expect(call_tool).to include(:sessions)
    end
  end

  describe Ai::AvatarTools do
    it_behaves_like "the avatar visitor session list" do
      def call_tool(input)
        described_class.new(user: user, workspace: workspace).execute("get_visitor_sessions", input.stringify_keys)
      end

      def tool_error(input)
        call_tool(input).fetch(:error)
      end
    end
  end
end
