# frozen_string_literal: true

require "rails_helper"

# The avatar's automation tools (spec 13.2, 13.3). They allow and refuse what
# the endpoints do; turning one on is shown to the person and waits for their
# confirmation (13.2 rule 4); webhook secrets are never returned (rule 6).
RSpec.describe Ai::AvatarToolRegistry, "#automation_tools" do
  include_context "with every module on"
  include_context "with an assistant chat"
  include ActiveSupport::Testing::TimeHelpers

  # Step 2 makes a Studio image, so the workspace is on a plan with Studio.
  let(:workspace) { create(:workspace, time_zone: "America/New_York").tap { |ws| put_on_plan(ws, "team") } }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:user) { admin }
  let(:account) { create(:social_account, workspace: workspace, user: admin) }
  let(:campaign) { create(:campaign, workspace: workspace, title: "Find the Growth Constraint First") }
  let(:feed) { RssFeed.create!(workspace: workspace, creator: admin, name: "GrowthCast blog", url: "https://example.com/feed.xml") }
  let(:template) do
    definition = Studio::TemplateSchema.normalize(
      layers: [{ id: "headline", type: "text", x: 40, y: 40, width: 1000, height: 200, text: "Sample", bind: "{{title}}" }]
    )
    workspace.studio_templates.create!(name: "Article card", created_by: admin, status: "ready", definition: definition)
  end
  let(:automation) do
    workspace.automations.create!(name: "Blog article to scheduled post", created_by: admin, trigger_type: "rss_item",
                                  rss_feed: feed, studio_template: template, campaign: campaign, social_account_ids: [account.id])
  end

  before { allow(PosthogService).to receive(:capture) }

  def run_tool(name, as: user, **args)
    described_class.registry_for(user: as, workspace: workspace, conversation: conversation, turn: turn).find(name).call(args)
  end

  it "registers the tools in the schema the MCP reads" do
    names = described_class.schema_definitions.map { |tool| tool.dig(:function, :name).to_s }

    expect(names).to include("get_automations", "create_automation", "update_automation", "enable_automation",
                             "disable_automation", "test_automation", "get_automation_runs")
    expect(names).not_to include("delete_automation", "rotate_automation_secret")
  end

  it "lists automations with their sentences for members" do
    automation
    listed = run_tool(:get_automations, as: member)

    expect(listed).to include(total: 1, enabled: 0, runs_this_month: 0)
    expect(listed[:automations].first[:summary]).to start_with("When a new item appears in GrowthCast blog")
  end

  it "creates automations off, never returns a webhook secret, and refuses members" do
    created = run_tool(:create_automation, name: "Webhook to post", trigger_type: "webhook")
    expect(created).to include(success: true)
    expect(created[:message]).to start_with("Created, and off. Before it can be turned on:")
    hook = Automation.find(created.dig(:automation, :id))
    expect(created.to_s).not_to include(hook.webhook_secret)
    expect(run_tool(:get_automations, automation_id: hook.id).to_s).not_to include(hook.webhook_secret)

    refused = run_tool(:create_automation, as: member, name: "Mine", trigger_type: "rss_item")
    expect(refused).to include(success: false, error: "Only a workspace admin can create, change, turn on, test or delete automations.")
  end

  describe "turning one on" do
    it "shows the sentence and what happens next, and turns it on only when the person confirms" do
      prepared = run_tool(:enable_automation, automation_id: automation.id)
      expect(prepared).to include(success: true, confirmation_required: true, saved: false)
      expect(automation.reload.enabled).to be(false)

      notice = show_preview
      expect(notice).to include("**Not turned on yet.**", "**Turn on automation: Blog article to scheduled post**",
                                "> When a new item appears in GrowthCast blog",
                                "It runs on the next new item in GrowthCast blog", "Reply **confirm** to turn it on")

      done = confirm("confirm")
      expect(done).to include(success: true)
      expect(automation.reload.enabled).to be(true)
    end

    it "does nothing when the reply is not a confirmation" do
      run_tool(:enable_automation, automation_id: automation.id)
      show_preview

      expect(confirm("maybe later")).to include(success: false)
      expect(automation.reload.enabled).to be(false)
    end

    it "does not turn on an automation changed after it was shown" do
      run_tool(:enable_automation, automation_id: automation.id)
      show_preview
      travel(1.second) { automation.update!(hold_for_approval: true) }

      expect(confirm("confirm")[:error]).to eq(
        "That automation changed after you saw it, so it was not turned on. Prepare it again."
      )
      expect(automation.reload.enabled).to be(false)
    end

    it "refuses members, and automations that cannot run yet, before anything is prepared" do
      expect(run_tool(:enable_automation, as: member, automation_id: automation.id)).to include(success: false)

      automation.update!(social_account_ids: [])
      refused = run_tool(:enable_automation, automation_id: automation.id)
      expect(refused[:error]).to eq("It cannot be turned on yet: Choose at least one connected account.")
      expect(publishing.preview_notice).to be_nil
    end
  end

  it "turns one off at once, and turns off an enabled one an edit leaves unable to run" do
    automation.update!(enabled: true)
    updated = run_tool(:update_automation, automation_id: automation.id, social_account_ids: [])
    expect(updated[:message]).to eq("Saved, and turned off: Choose at least one connected account.")

    automation.update!(enabled: true, social_account_ids: [account.id])
    expect(run_tool(:disable_automation, automation_id: automation.id)).to include(success: true, message: "Turned off.")
    expect(automation.reload.enabled).to be(false)
    expect(run_tool(:disable_automation, as: member, automation_id: automation.id)).to include(success: false)
  end

  it "starts a test run and lists runs" do
    allow(AutomationRunJob).to receive(:perform_later)
    tested = run_tool(:test_automation, automation_id: automation.id)
    expect(tested).to include(success: true)
    expect(tested[:run]).to include(test: true, status: "running")

    runs = run_tool(:get_automation_runs, as: member, automation_id: automation.id)
    expect(runs).to include(total: 1)
    expect(run_tool(:test_automation, as: member, automation_id: automation.id)).to include(success: false)
  end

  it "says the module is off when it is" do
    allow(FeatureFlagService).to receive(:evaluate).and_return({})
    expect(run_tool(:get_automations)).to include(success: false, code: "module_disabled")
  end
end
