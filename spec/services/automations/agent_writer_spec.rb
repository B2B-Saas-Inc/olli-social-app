# frozen_string_literal: true

require "rails_helper"

# An automation whose writer is "agents": the platform writer agent writes the
# post, and the post always waits for an admin, whatever the schedule says.
RSpec.describe Automations::AgentWriter, :aggregate_failures do
  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:linkedin) { create(:social_account, workspace: workspace, user: admin) }
  let(:campaign) { create(:campaign, workspace: workspace, title: "Find the Growth Constraint First") }
  let(:automation) do
    workspace.automations.create!(name: "Blog to LinkedIn", created_by: admin, trigger_type: "webhook", campaign: campaign,
                                  social_account_ids: [linkedin.id], writer: "agents", schedule_mode: "immediately")
  end
  let(:source) do
    Automations::Source.new(title: "A metrics dashboard", url: "https://example.com/posts/1", summary: "How to read it.")
  end
  let(:inputs) { [] }
  let(:output) { { "candidates" => [{ "text" => "Our dashboard fits on a page. https://example.com/posts/1" }] } }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    allow(Agents::PlatformWriter).to receive(:run) do |input:, **|
      inputs << input
      AgentRun.create!(workspace: workspace, user: admin, agent: "platform_writer", trigger: "event", status: "succeeded",
                       input: input, output: output, trace_id: "t", span_id: SecureRandom.uuid)
    end
  end

  it "has the writer agent write for the account's network, from the item and the campaign" do
    writer = described_class.new(automation)
    content, prompt = writer.call(source)

    expect(content).to eq("Our dashboard fits on a page. https://example.com/posts/1")
    expect(prompt).to be_nil
    expect(writer.agent_run).to be_a(AgentRun)
    expect(inputs.sole).to include("platform" => "linkedin", "author_id" => admin.id,
                                   "sources" => [{ "url" => "https://example.com/posts/1", "text" => source.brief }],
                                   "direction" => "End the post with this link: https://example.com/posts/1")
    expect(inputs.sole["goal"]).to include("A metrics dashboard").and include("Find the Growth Constraint First")
  end

  it "stops the step, in words, when agents are off, the writer needs a detail or no account suits it" do
    allow(FeatureFlagService).to receive(:enabled?).and_return(false)
    expect { described_class.new(automation).call(source) }
      .to raise_error(Automations::Writer::Failed, "Agents are not turned on for this workspace.")

    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    output.replace("needs_detail" => "When does it launch?", "candidates" => [])
    expect { described_class.new(automation).call(source) }
      .to raise_error(Automations::Writer::Failed, /needs a detail.*When does it launch\?/)

    youtube = create(:social_account, workspace: workspace, user: admin, platform_name: "youtube")
    automation.update!(social_account_ids: [youtube.id])
    expect { described_class.new(automation).call(source) }
      .to raise_error(Automations::Writer::Failed, /LinkedIn, X, Facebook, Instagram, Threads and Bluesky only/)
  end

  describe "the automation" do
    it "always holds what agents write, says so, and says what stops it" do
      expect(automation.holds_for_approval?).to be(true)
      expect(automation.summary).to include("have agents write a post from Find the Growth Constraint First, attach")
      expect(automation.summary).to end_with("hold it for approval before it goes to LinkedIn.")
      expect(automation.send(:agent_problems)).to be_empty

      allow(FeatureFlagService).to receive(:enabled?).and_return(false)
      expect(automation.readiness_problems).to include("Agents are not turned on for this workspace.")
    end

    it "writes for LinkedIn first, as before, when it also posts to a newer network" do
      bluesky = create(:social_account, workspace: workspace, user: admin, platform_name: "bluesky")
      automation.update!(social_account_ids: [bluesky.id, linkedin.id])
      expect(automation.agent_platform).to eq("linkedin")
      automation.update!(social_account_ids: [bluesky.id])
      expect(automation.agent_platform).to eq("bluesky")
    end

    it "keeps a campaign-written automation as it was" do
      automation.update!(writer: "campaign")
      expect(automation.holds_for_approval?).to be(false)
      expect(automation.summary).to include("write a post from Find").and include("post it on LinkedIn straight away")
    end
  end

  describe "a run" do
    let(:asset) do
      workspace.assets.create!(name: "Card", asset_type: :link, source_url: "https://example.com/a", uploaded_by_id: admin.id)
    end

    before do
      allow_any_instance_of(Automations::Runner).to receive(:make_image).and_return(double(asset_id: asset.id)) # rubocop:disable RSpec/AnyInstance
    end

    def run!(**attributes)
      run = AutomationRun.create!(workspace: workspace, automation: automation,
                                  payload: { "title" => source.title, "url" => source.url }, **attributes)
      Automations::Runner.new(run).call.reload
    end

    it "holds the post for approval, even set to post straight away, with the writer run on the draft" do
      run = run!

      expect(run.status).to eq("held")
      expect(run.draft).to have_attributes(approval_state: "waiting", agent_run: AgentRun.sole,
                                           content: "Our dashboard fits on a page. https://example.com/posts/1")
      expect(CalendarEvent.count).to eq(0)
    end

    it "stops at step 3 with the agents' reason" do
      allow(FeatureFlagService).to receive(:enabled?).and_return(false)
      run = run!

      expect(run).to have_attributes(status: "failed", failed_step: 3, error: "Agents are not turned on for this workspace.")
    end
  end
end
