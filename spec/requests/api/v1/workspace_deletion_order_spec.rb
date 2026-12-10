# frozen_string_literal: true

require "rails_helper"

# Rails destroys a workspace's associations in the order they are declared, so
# rows that reference another workspace-owned row have to go before it.
RSpec.describe "Workspace deletion order", type: :request do
  let(:workspace_records) do
    [
      Integration, SocialAccount, FollowerSnapshot, Asset, RssFeed, RssFeedItem, CampaignRssFeed,
      ICP, CampaignICP, Industry, CampaignIndustry, Product, CampaignProduct, ProductMembership,
      Team, TeamMembership, CampaignTeam, Campaign, CampaignAssignment, TrackedProfile, ComposePrompt, Draft, CalendarEvent, RecurrenceSeries,
      ExtensionToken, ExtensionAnalyticsSnapshot, IncentiveReward, PointRedemption,
      AiConversation, AiMessage, AmplificationPost, AmplificationParticipant,
      SupportTicket, SupportTicketMessage, SlackChannelLink
    ]
  end
  let(:owner) { create(:user) }
  let!(:workspace) { create(:workspace, owner: owner) }

  def delete_workspace
    delete "/v1/workspaces/#{workspace.id}", headers: auth_headers_for(owner)
  end

  def create_integration(in_workspace = workspace)
    create(:integration, workspace: in_workspace, user: in_workspace.owner)
  end

  def create_follower_snapshot(in_workspace = workspace, integration: create_integration(in_workspace))
    FollowerSnapshot.create!(workspace: in_workspace, integration: integration,
                             follower_count: 10, snapshot_date: Date.current)
  end

  def create_asset(in_workspace = workspace)
    Asset.create!(workspace: in_workspace, uploader: in_workspace.owner, name: "Feed image", asset_type: :image)
  end

  def create_rss_feed_item(in_workspace = workspace, asset: create_asset(in_workspace))
    feed = RssFeed.create!(workspace: in_workspace, creator: in_workspace.owner,
                           url: "https://example.com/#{SecureRandom.hex(4)}.xml")
    RssFeedItem.create!(workspace: in_workspace, rss_feed: feed, asset: asset,
                        guid: SecureRandom.uuid, url: "https://example.com/post")
  end

  def create_campaign_with_catalog(rss_feed)
    product = Product.create!(workspace: workspace, creator: owner, name: "Widget")
    ProductMembership.create!(product: product, user: owner)

    create(:campaign, workspace: workspace, creator: owner, products: [product], rss_feeds: [rss_feed],
                      icps: [ICP.create!(workspace: workspace, creator: owner, name: "Founders")],
                      industries: [Industry.create!(workspace: workspace, creator: owner, name: "Software")])
  end

  def create_campaign_references(campaign)
    team = Team.create!(workspace: workspace, creator: owner, name: "Sales")
    TeamMembership.create!(team: team, user: owner)
    campaign.teams << team
    CampaignAssignment.create!(campaign: campaign, user: owner)
    TrackedProfile.create!(workspace: workspace, campaign: campaign, added_by: owner,
                           profile_type: "influencer", display_name: "Acme")
    ComposePrompt.create!(workspace: workspace, campaign: campaign, created_by: owner,
                          title: "Launch", body: "Write about the launch", category: "custom")
    create(:draft, workspace: workspace, user: owner, campaign: campaign)
  end

  def create_calendar_events(campaign, integration, asset)
    social_account = create(:social_account, workspace: workspace, user: owner, integration: integration)
    create(:calendar_event, workspace: workspace, user: owner, campaign: campaign,
                            social_account: social_account, content: "Launch day",
                            recurrence_series: create(:recurrence_series, workspace: workspace))
    # Still waiting to go out, which would stop the asset being deleted on its own.
    create(:calendar_event, workspace: workspace, user: owner, media_asset: asset)
  end

  # Integration, asset, feed and campaign, with the rows that point at them.
  def create_connected_records
    integration = create_integration
    asset = create_asset
    campaign = create_campaign_with_catalog(create_rss_feed_item(asset: asset).rss_feed)
    create_follower_snapshot(integration: integration)
    create_campaign_references(campaign)
    create_calendar_events(campaign, integration, asset)
    SlackChannelLink.create!(workspace: workspace, team_id: "T1", channel_id: "C1")
  end

  def create_extension_and_reward_records
    token = ExtensionToken.create!(workspace: workspace, user: owner)
    ExtensionAnalyticsSnapshot.create!(workspace: workspace, user: owner, extension_token: token,
                                       snapshot_type: ExtensionAnalyticsSnapshot::SNAPSHOT_TYPES.first,
                                       data: { "views" => 1 }, collected_at: Time.current)
    reward = IncentiveReward.create!(workspace: workspace, name: "Mug", reward_type: "swag", point_cost: 5)
    PointRedemption.create!(workspace: workspace, user: owner, incentive_reward: reward, points_spent: 5)
  end

  # The remaining tables that reference another table owned by the workspace.
  def create_member_activity
    create_extension_and_reward_records
    create(:ai_message, ai_conversation: create(:ai_conversation, workspace: workspace, user: owner))
    post = AmplificationPost.create!(workspace: workspace, submitted_by: owner,
                                     platform: "linkedin", original_post_id: "post-1")
    AmplificationParticipant.create!(amplification_post: post, user: owner)
    account = create(:social_account, workspace: workspace, user: owner)
    action = post.amplification_actions.create!(workspace: workspace, user: owner, social_account: account, platform: "linkedin",
                                                kind: "repost", status: "verified", verified_at: Time.current)
    Points::Ledger.new.amplification(action)
    ticket = SupportTicket.create!(workspace: workspace, user: owner, subject: "Help")
    SupportTicketMessage.create!(support_ticket: ticket, user: owner, body: "Please help")
  end

  describe "DELETE /v1/workspaces/:id" do
    it "deletes a workspace that has a follower snapshot" do
      snapshot = create_follower_snapshot
      kept = create_follower_snapshot(create(:workspace))

      delete_workspace

      expect(response).to have_http_status(:ok)
      expect(Workspace.exists?(workspace.id)).to be(false)
      expect(FollowerSnapshot.exists?(snapshot.id)).to be(false)
      expect(Integration.exists?(snapshot.integration_id)).to be(false)
      expect(FollowerSnapshot.exists?(kept.id)).to be(true)
    end

    it "deletes a workspace that has an RSS feed item with an asset" do
      create_rss_feed_item
      kept = create_rss_feed_item(create(:workspace))

      delete_workspace

      expect(response).to have_http_status(:ok)
      expect(Workspace.exists?(workspace.id)).to be(false)
      expect(RssFeed.ids).to contain_exactly(kept.rss_feed_id)
      expect(RssFeedItem.ids).to contain_exactly(kept.id)
      expect(Asset.ids).to contain_exactly(kept.asset_id)
    end

    it "deletes a workspace that has a tracked profile and a compose prompt on a campaign" do
      campaign = create(:campaign, workspace: workspace, creator: owner)
      profile = TrackedProfile.create!(workspace: workspace, campaign: campaign, added_by: owner,
                                       profile_type: "influencer", display_name: "Acme")
      prompt = ComposePrompt.create!(workspace: workspace, campaign: campaign, created_by: owner,
                                     title: "Launch", body: "Write about the launch", category: "custom")

      delete_workspace

      expect(response).to have_http_status(:ok)
      expect(Workspace.exists?(workspace.id)).to be(false)
      expect(TrackedProfile.exists?(profile.id)).to be(false)
      expect(ComposePrompt.exists?(prompt.id)).to be(false)
    end

    it "deletes a workspace whose records reference one another" do
      create_connected_records
      create_member_activity

      expect { delete_workspace }.to change(Workspace, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(workspace_records.reject(&:none?)).to be_empty
      expect(User.exists?(owner.id)).to be(true)
    end
  end
end
