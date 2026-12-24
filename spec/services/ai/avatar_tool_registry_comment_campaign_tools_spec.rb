# frozen_string_literal: true

require "rails_helper"

# The avatar's Comment to DM tools. They allow and refuse what the endpoints
# do, and nobody is messaged until the person has seen every message and confirmed.
RSpec.describe Ai::AvatarToolRegistry, "#comment_campaign_tools" do
  include_context "with every module on"
  include_context "with an assistant chat"
  include ActiveSupport::Testing::TimeHelpers

  let(:workspace) { create(:workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:user) { admin }
  let(:account) do
    create(:social_account, workspace: workspace, user: admin, platform_name: "instagram", account_type: "organization",
                            name: "Suomi Daily").tap { |row| row.integration.update!(scopes: CommentCampaign::SCOPES["instagram"]) }
  end
  let(:details) do
    { name: "Guide", social_account_id: account.id, keywords: ["guide"], asks: %w[follow like], message: "Here it is:",
      link_url: "https://example.com/guide", opening_message: "Reply YES.", follow_message: "A follow would be lovely.",
      public_reply: "{Sent|Just sent it}!" }
  end
  let(:campaign) { workspace.comment_campaigns.create!(created_by: admin, **details) }
  let(:client) { instance_double(CommentCampaigns::Client, subscribe!: nil, posts: [{ id: "p1", title: "Hello", url: "https://x.test" }]) }

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("COMPANY_DM_WRITE_ACCOUNTS", "").and_return(account.id)
    allow(CommentCampaigns::Client).to receive(:new).and_return(client)
  end

  def run_tool(name, as: user, **args)
    described_class.registry_for(user: as, workspace: workspace, conversation: conversation, turn: turn).find(name).call(args)
  end

  it "registers the tools in the schema the assistant reads, without delete" do
    names = described_class.schema_definitions.map { |tool| tool.dig(:function, :name).to_s }

    expect(names).to include("get_comment_campaigns", "create_comment_campaign", "update_comment_campaign", "enable_comment_campaign",
                             "disable_comment_campaign", "get_comment_campaign_people", "get_comment_campaign_posts")
    expect(names).not_to include("delete_comment_campaign")
  end

  it "creates a campaign off, says what is missing, and refuses members and unknown accounts" do
    created = run_tool(:create_comment_campaign, name: "Guide", social_account_id: account.id)
    expect(created).to include(success: true)
    expect(created[:message]).to include("Created, and off.", "Add at least one keyword.")
    expect(created[:campaign]).to include(enabled: false, account: "Suomi Daily")

    expect(run_tool(:create_comment_campaign, as: member, name: "Mine")[:error]).to start_with("Only a workspace admin")
    expect(run_tool(:create_comment_campaign, name: "Other", social_account_id: SecureRandom.uuid)[:error])
      .to eq(Ai::CommentCampaignTools::NO_ACCOUNT)
  end

  describe "turning one on" do
    it "shows every message first and turns it on only when the person confirms", :aggregate_failures do
      expect(run_tool(:enable_comment_campaign, campaign_id: campaign.id)).to include(confirmation_required: true, saved: false)
      expect(campaign.reload).not_to be_enabled

      expect(show_preview).to include("**Not turned on yet.**", "**Turn on Comment to DM: Guide**", "“guide” on any post of Suomi Daily",
                                      "> Reply YES.", "> If you can, please like the post.", "> A follow would be lovely.",
                                      "> https://example.com/guide", "> {Sent|Just sent it}!", "Reply **confirm** to turn it on")
      expect(client).not_to have_received(:subscribe!)

      expect(confirm("confirm")).to include(success: true, message: "Turned on: Guide.")
      expect(campaign.reload).to be_enabled
      expect(client).to have_received(:subscribe!).once
    end

    it "does nothing without a confirmation, or when it changed after it was shown" do
      run_tool(:enable_comment_campaign, campaign_id: campaign.id)
      show_preview
      expect(confirm("maybe later")).to include(success: false)

      run_tool(:enable_comment_campaign, campaign_id: campaign.id)
      show_preview
      travel(1.second) { campaign.update!(message: "Something else:") }
      expect(confirm("confirm")[:error]).to start_with("That campaign changed after you saw it")
      expect(campaign.reload).not_to be_enabled
    end

    it "refuses members and campaigns that are not ready" do
      expect(run_tool(:enable_comment_campaign, as: member, campaign_id: campaign.id)).to include(success: false)

      campaign.update!(keywords: [])
      expect(run_tool(:enable_comment_campaign, campaign_id: campaign.id)[:problems]).to eq(["Add at least one keyword."])
      expect(publishing.preview_notice).to be_nil
    end
  end

  it "turns a campaign that is on off when it changes, so the new messages are confirmed too" do
    campaign.update!(enabled: true, enabled_at: Time.current)

    expect(run_tool(:update_comment_campaign, campaign_id: campaign.id, message: "New:")[:message]).to start_with("Saved, and turned off.")
    expect(campaign.reload).to have_attributes(enabled: false, message: "New:", keywords: ["guide"])
  end

  it "lets members read campaigns and people, and lists posts for admins" do
    campaign
    expect(run_tool(:get_comment_campaigns, as: member)).to include(total: 1, enabled: 0)
    expect(run_tool(:get_comment_campaign_people, as: member, campaign_id: campaign.id)).to eq(people: [], total: 0)
    expect(run_tool(:get_comment_campaign_posts, social_account_id: account.id)[:posts].first).to include(id: "p1")
    expect(run_tool(:get_comment_campaign_posts, as: member, social_account_id: account.id)).to include(success: false)
  end

  it "reaches no other workspace's campaign, and says when the module is off" do
    other = create(:workspace).comment_campaigns.create!(name: "Theirs")
    expect(run_tool(:get_comment_campaigns, campaign_id: other.id)[:error]).to start_with("Campaign not found")

    allow(FeatureFlagService).to receive(:evaluate).and_return({})
    expect(run_tool(:get_comment_campaigns)).to include(success: false, code: "module_disabled")
  end
end
