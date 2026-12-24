# frozen_string_literal: true

require "rails_helper"

# The rows Olli's agents keep that name a user, kept apart so each list stays
# readable. The lambdas run inside an example.
module AgentReferenceRows
  # A person's voice card and own rules go with them.
  PERSONAL = {
    "context_entries.author_id" => lambda {
      ContextEntry.create!(workspace: workspace, author: user, kind: "voice", body: "Short lines.", source_type: "agent")
    },
    # Assistants the person signed in to Olli.
    "agent_oauth_codes.user_id" => lambda {
      agent_client.agent_oauth_codes.create!(user: user, code_digest: "c", redirect_uri: "https://claude.ai/api/mcp/auth_callback",
                                             code_challenge: "x", expires_at: 5.minutes.from_now)
    },
    "agent_oauth_tokens.user_id" => lambda {
      agent_client.agent_oauth_tokens.create!(user: user, grant_id: SecureRandom.uuid, access_token_digest: "a",
                                              refresh_token_digest: "r", expires_at: 1.hour.from_now,
                                              refresh_expires_at: 60.days.from_now)
    }
  }.freeze

  SHARED = {
    "agent_runs.user_id" => lambda {
      AgentRun.create!(workspace: workspace, user: user, agent: "writer", trigger: "user", trace_id: "t", span_id: "s")
    },
    "context_entries.created_by_id" => lambda {
      ContextEntry.create!(workspace: workspace, created_by: user, kind: "rule", body: "No emojis.", source_type: "user")
    },
    "context_entries.approved_by_id" => lambda {
      ContextEntry.create!(workspace: workspace, approved_by: user, kind: "fact", body: "400 teams.", source_type: "agent")
    },
    # Who approved or turned down a teammate's waiting draft.
    "drafts.approved_by_id" => lambda {
      create(:draft, workspace: workspace, user: owner, approved_by: user, approval_state: "rejected")
    },
    # An Olli admin who started a writer prompt eval, or let a failed one through.
    "prompt_evals.started_by_id" => lambda {
      PromptEval.create!(prompt_name: "agent_writer_linkedin", version: 2, started_by: user)
    },
    "prompt_evals.accepted_by_id" => lambda {
      PromptEval.create!(prompt_name: "agent_writer_linkedin", version: 1, status: "accepted", accepted_by: user,
                         accepted_at: Time.current)
    }
  }.freeze
end

# Every foreign key to users, and a row that uses it. The lambdas run inside an
# example.
module UserReferenceRows
  # Rows that are only about the user.
  PERSONAL = {
    "user_streaks.user_id" => -> { UserStreak.create!(user: user, workspace: workspace) },
    "goals.user_id" => -> { Goal.create!(user: user, workspace: workspace, kind: "publish_posts", target: 1, period: "week") },
    "user_point_balances.user_id" => -> { UserPointBalance.create!(user: user, workspace: workspace) },
    "user_achievements.user_id" => lambda {
      UserAchievement.create!(user: user, workspace: workspace,
                              achievement_type: UserAchievement::TYPES.first, earned_at: Time.current)
    },
    "writing_samples.user_id" => -> { WritingSample.create!(user: user, workspace: workspace, title: "t", content: "c") },
    "notification_preferences.user_id" => -> { NotificationPreference.create!(user: user, workspace: workspace) },
    "product_memberships.user_id" => lambda {
      workspace.products.create!(name: "P", creator: owner).product_memberships.create!(user: user)
    },
    "team_memberships.user_id" => lambda {
      workspace.teams.create!(name: "T", creator: owner).team_memberships.create!(user: user)
    },
    "campaign_assignments.user_id" => -> { campaign_by(owner).campaign_assignments.create!(user: user) },
    "workspace_memberships.user_id" => -> { user.membership_for(workspace) },
    "oauth_tokens.user_id" => -> { OAuthToken.create!(user: user, provider: "google_oauth2", uid: "g-1") },
    "api_keys.user_id" => -> { ApiKey.generate_for(user, name: "k")[:api_key] },
    "email_confirmation_tokens.user_id" => -> { EmailConfirmationToken.create!(user: user) },
    "extension_tokens.user_id" => -> { ExtensionToken.create!(user: user, workspace: workspace) },
    "extension_analytics_snapshots.user_id" => -> { extension_snapshot_by(user) },
    "notifications.user_id" => lambda {
      Notification.create!(user: user, workspace: workspace, title: "t", notification_type: Notification::TYPES.first)
    },
    "onboarding_states.user_id" => -> { OnboardingState.create!(user: user, workspace: workspace) },
    "checklist_items.user_id" => -> { ChecklistItem.create!(user: user, workspace: workspace, item_key: "k") },
    "ai_usage_logs.user_id" => -> { AiUsageLog.create!(user: user, workspace: workspace, feature: "f", model_name: "m") },
    "ai_conversations.user_id" => -> { create(:ai_conversation, user: user, workspace: workspace) },
    "drafts.user_id" => -> { create(:draft, user: user, workspace: workspace) },
    "calendar_events.user_id" => -> { create(:calendar_event, user: user, workspace: workspace) },
    "integrations.user_id" => -> { create(:integration, user: user, workspace: workspace) },
    # The person's own Figma sign-in, which Studio imports frames with.
    "figma_connections.user_id" => -> { workspace.figma_connections.create!(user: user, access_token: "t") },
    "social_accounts.user_id" => -> { create(:social_account, user: user, workspace: workspace) },
    "slack_amplifications.user_id" => lambda {
      SlackAmplification.create!(user: user, workspace: workspace, team_id: "TEAM", channel_id: "C123", message: "Posted")
    },
    "support_tickets.user_id" => -> { ticket_by(user) },
    "amplification_participants.user_id" => -> { amplification_post_by(owner).amplification_participants.create!(user: user) },
    "amplification_actions.user_id" => lambda {
      amplification_post_by(owner).amplification_actions.create!(workspace: workspace, user: user, platform: "facebook",
                                                                 kind: "share", status: "self_reported")
    },
    "point_entries.user_id" => lambda {
      PointEntry.create!(workspace: workspace, user: user, kind: "draft_created", points: 1, key: "draft:x", occurred_at: Time.current)
    },
    "referrals.referrer_id" => -> { Referral.create!(referrer: user, referred_user: owner) },
    "referrals.referred_user_id" => -> { Referral.create!(referrer: owner, referred_user: user) }
  }.merge(AgentReferenceRows::PERSONAL).freeze

  # Rows that belong to the workspace or to someone else. They stay, and forget
  # who the user was.
  SHARED = {
    "campaigns.created_by_id" => -> { campaign_by(user) },
    "assets.uploaded_by_id" => -> { workspace.assets.create!(name: "a", asset_type: :link, uploader: user) },
    "brand_fonts.uploaded_by_id" => -> { create(:brand_font, workspace: workspace, uploader: user) },
    "rss_feeds.creator_id" => -> { workspace.rss_feeds.create!(url: "https://example.com/feed", creator: user) },
    "feed_items.submitted_by_id" => -> { feed_item_by(submitted_by: user) },
    "feed_items.approved_by_id" => -> { feed_item_by(approved_by: user, status: "approved") },
    "feed_items.dismissed_by_id" => -> { feed_item_by(dismissed_by: user, status: "dismissed", dismissed_at: Time.current) },
    "feed_items.pinned_by_id" => -> { feed_item_by(pinned_by: user, status: "approved", pinned_at: Time.current) },
    "post_preview_links.created_by_id" => lambda {
      event = create(:calendar_event, user: owner, workspace: workspace)
      PostPreviewLink.create!(calendar_event: event, workspace: workspace, created_by: user)
    },
    "teams.created_by_id" => -> { workspace.teams.create!(name: "T", creator: user) },
    "products.created_by_id" => -> { workspace.products.create!(name: "P", creator: user) },
    "icps.created_by_id" => -> { workspace.icps.create!(name: "I", creator: user) },
    "industries.created_by_id" => -> { workspace.industries.create!(name: "I", creator: user) },
    "comment_campaigns.created_by_id" => -> { CommentCampaign.create!(workspace: workspace, created_by: user, name: "Guide") },
    "compose_prompts.created_by_id" => -> { ComposePrompt.create!(workspace: workspace, created_by: user, title: "t", body: "b") },
    "mention_profiles.created_by_id" => lambda {
      workspace.mention_profiles.create!(created_by: user, source_key: "linkedin:urn:li:person:x", name: "X")
    },
    "tracked_profiles.added_by_id" => lambda {
      workspace.tracked_profiles.create!(added_by: user, profile_type: "vip", display_name: "V")
    },
    "tracked_profiles.user_id" => lambda {
      workspace.tracked_profiles.create!(added_by: owner, user: user, profile_type: "vip", display_name: "V")
    },
    "amplification_posts.submitted_by_id" => -> { amplification_post_by(user) },
    "workspace_invitations.invited_by_id" => lambda {
      workspace.workspace_invitations.create!(inviter: user, email: "new@example.com")
    },
    "workspace_memberships.invited_by_id" => -> { owner.membership_for(workspace).tap { |m| m.update!(inviter: user) } },
    "calendar_events.assigned_to_id" => -> { create(:calendar_event, user: owner, workspace: workspace, assigned_to: user) },
    "support_ticket_messages.user_id" => -> { ticket_by(owner).support_ticket_messages.create!(user: user, body: "Reply") },
    "point_redemptions.user_id" => -> { redemption_by(user, status: :fulfilled) },
    "point_redemptions.approved_by_id" => -> { redemption_by(owner, status: :approved, approved_by: user) },
    "feature_usages.user_id" => -> { FeatureUsage.increment_usage!(workspace_id: workspace.id, feature: "drafts", user_id: user.id) },
    "users.referred_by_id" => -> { owner.tap { |o| o.update_column(:referred_by_id, user.id) } },
    "studio_templates.created_by_id" => -> { studio_template_by(user) },
    "automations.created_by_id" => -> { workspace.automations.create!(name: "A", trigger_type: "webhook", created_by: user) },
    "studio_renders.created_by_id" => lambda {
      studio_template_by(owner).studio_renders.create!(
        created_by: user, asset: workspace.assets.create!(name: "r", asset_type: :image, uploader: owner)
      )
    }
  }.merge(AgentReferenceRows::SHARED).freeze

  # Refuses the deletion, see below.
  BLOCKING = %w[admin_audit_logs.admin_id workspaces.owner_id].freeze
end

# What happens to every row that points at a user when the account is deleted,
# by the user or by a superadmin.
RSpec.describe "Deleting a user with rows in other tables", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }
  let!(:user) { member_of(workspace) }
  let(:error) { response.parsed_body["error"] }

  def delete_own_account(account = user)
    delete "/v1/profile", params: { current_password: "password123!" },
                          headers: auth_headers_for(account), as: :json
  end

  def delete_as_superadmin(account = user, admin: create(:user, :superadmin))
    delete "/v1/admin/users/#{account.id}", headers: auth_headers_for(admin)
  end

  def campaign_by(author)
    create(:campaign, workspace: workspace, creator: author)
  end

  def feed_item_by(**attributes)
    url = "https://example.com/#{SecureRandom.hex(4)}"
    workspace.feed_items.create!(source_type: "clip", url: url, canonical_url: url, **attributes)
  end

  def amplification_post_by(author)
    workspace.amplification_posts.create!(submitted_by: author, platform: "linkedin", original_post_id: "urn:li:1")
  end

  def ticket_by(author)
    workspace.support_tickets.create!(user: author, subject: "Help")
  end

  def reward
    @reward ||= workspace.incentive_rewards.create!(name: "Card", point_cost: 10, reward_type: "gift_card")
  end

  def redemption_by(redeemer, **attributes)
    workspace.point_redemptions.create!(user: redeemer, incentive_reward: reward, points_spent: 10, **attributes)
  end

  def studio_template_by(author)
    workspace.studio_templates.create!(created_by: author, name: "T", status: "failed")
  end

  def agent_client
    AgentOAuthClient.create!(name: "Claude", redirect_uris: ["https://claude.ai/api/mcp/auth_callback"])
  end

  def extension_snapshot_by(author)
    token = ExtensionToken.create!(user: author, workspace: workspace)
    ExtensionAnalyticsSnapshot.create!(user: author, workspace: workspace, extension_token: token,
                                       snapshot_type: "follower_growth", data: { count: 5 }, collected_at: Time.current)
  end

  # A new foreign key to users has to be given one of the outcomes above.
  it "covers every foreign key to users" do
    connection = ActiveRecord::Base.connection
    references = connection.tables.flat_map do |table|
      connection.foreign_keys(table).select { |key| key.to_table == "users" }.map { |key| "#{table}.#{key.column}" }
    end

    expect(UserReferenceRows::PERSONAL.keys + UserReferenceRows::SHARED.keys + UserReferenceRows::BLOCKING).to match_array(references)
  end

  { "DELETE /v1/profile" => :delete_own_account, "DELETE /v1/admin/users/:id" => :delete_as_superadmin }.each do |endpoint, request|
    describe endpoint do
      UserReferenceRows::PERSONAL.each do |reference, build|
        it "deletes the user and their row in #{reference}" do
          row = instance_exec(&build)

          send(request)

          expect(response).to have_http_status(:ok)
          expect(User.exists?(user.id)).to be(false)
          expect(row.class.exists?(row.id)).to be(false)
        end
      end

      UserReferenceRows::SHARED.each do |reference, build|
        it "deletes the user and keeps the row in #{reference}" do
          row = instance_exec(&build)

          send(request)

          expect(response).to have_http_status(:ok)
          expect(User.exists?(user.id)).to be(false)
          expect(row.reload[reference.split(".").last]).to be_nil
        end
      end

      it "deletes a user who has rows in every table at once" do
        personal = UserReferenceRows::PERSONAL.except("workspace_memberships.user_id").values.map { |build| instance_exec(&build) }
        shared = UserReferenceRows::SHARED.except("teams.created_by_id", "products.created_by_id", "icps.created_by_id",
                                                  "industries.created_by_id", "rss_feeds.creator_id")
                                          .values.map { |build| instance_exec(&build) }

        send(request)

        expect(response).to have_http_status(:ok)
        expect(personal.reject { |row| row.class.exists?(row.id) }).to eq(personal)
        expect(shared.select { |row| row.class.exists?(row.id) }).to eq(shared)
      end

      context "when the user connected an account others use" do
        let(:integration) { create(:integration, user: user, workspace: workspace) }
        let(:page) do
          create(:social_account, user: user, workspace: workspace, integration: integration, account_type: "organization")
        end

        it "keeps the follower history" do
          snapshot = FollowerSnapshot.create!(integration: integration, workspace: workspace,
                                              snapshot_date: Date.current, follower_count: 42)

          send(request)

          expect(response).to have_http_status(:ok)
          expect(snapshot.reload).to have_attributes(integration_id: nil, follower_count: 42)
        end

        it "fails a teammate's scheduled post to it, where they can see why" do
          post = create(:calendar_event, user: owner, workspace: workspace, social_account: page, content: "Hello")

          send(request)

          expect(response).to have_http_status(:ok)
          expect(post.reload).to have_attributes(
            status: "failed", content: "Hello", social_account_id: nil, integration_id: nil,
            publish_error: "The connected account for this post was removed. Choose another account and schedule it again."
          )
        end

        it "leaves a teammate's published post and planning entry as they were" do
          published = create(:calendar_event, user: owner, workspace: workspace, social_account: page,
                                              content: "Out", status: :published)
          planned = create(:calendar_event, user: owner, workspace: workspace, integration: integration)

          send(request)

          expect(response).to have_http_status(:ok)
          expect(published.reload).to have_attributes(status: "published", publish_error: nil, integration_id: nil)
          expect(planned.reload).to have_attributes(status: "scheduled", publish_error: nil, integration_id: nil)
        end
      end

      it "rejects the user's pending redemptions and leaves decided ones alone" do
        pending_redemption = redemption_by(user)
        fulfilled = redemption_by(user, status: :fulfilled)

        send(request)

        expect(response).to have_http_status(:ok)
        expect(pending_redemption.reload).to have_attributes(
          status: "rejected", user_id: nil, admin_notes: "The account that asked for this was deleted."
        )
        expect(fulfilled.reload).to have_attributes(status: "fulfilled", admin_notes: nil)
      end

      context "when the user has admin audit records" do
        before do
          user.update!(superadmin: true)
          AdminAuditLog.create!(admin: user, action: "update_user", resource_type: "User", resource_id: owner.id)
          UserStreak.create!(user: user, workspace: workspace)
          redemption_by(user)
        end

        it "refuses, and changes nothing" do
          admin = create(:user, :superadmin)

          expect { request == :delete_as_superadmin ? delete_as_superadmin(user, admin: admin) : delete_own_account }
            .not_to(change { [User.count, AdminAuditLog.count, UserStreak.count, PointRedemption.pending.count] })

          expect(response).to have_http_status(:unprocessable_content)
          expect(error["code"]).to eq("HAS_ADMIN_AUDIT_RECORDS")
        end
      end
    end
  end

  describe "DELETE /v1/admin/users/:id for a workspace owner" do
    it "refuses, names the workspaces and records no deletion" do
      expect { delete_as_superadmin(owner) }.not_to(change { [Workspace.count, AdminAuditLog.count] })

      expect(response).to have_http_status(:unprocessable_content)
      expect(error["code"]).to eq("OWNS_WORKSPACES")
      expect(error["details"]).to eq("owned_workspaces" => [workspace.name])
      expect(User.exists?(owner.id)).to be(true)
    end
  end

  describe "DELETE /v1/admin/users/:id" do
    it "records who was deleted" do
      expect { delete_as_superadmin }.to change { AdminAuditLog.where(action: "destroy_user", resource_id: user.id).count }.by(1)
    end
  end

  describe "what is left behind" do
    let(:headers) { auth_headers_for(owner) }
    let(:base) { "/v1/workspaces/#{workspace.slug}" }

    before do
      UserReferenceRows::SHARED.except("users.referred_by_id").each_value { |build| instance_exec(&build) }
      delete_own_account
    end

    it "can still be listed" do
      %w[campaigns assets rss_feeds teams products icps industries compose_prompts tracked_profiles
         amplification_posts invitations calendar_events point_redemptions].each do |resource|
        get "#{base}/#{resource}", headers: headers

        expect(response).to have_http_status(:ok), "GET #{resource} answered #{response.status}: #{response.body}"
      end
    end

    it "can still be shown" do
      ticket = workspace.support_tickets.first
      {
        "campaigns" => workspace.campaigns.first,
        "assets" => workspace.assets.first,
        "rss_feeds" => workspace.rss_feeds.first,
        "amplification_posts" => workspace.amplification_posts.first
      }.each do |resource, record|
        get "#{base}/#{resource}/#{record.id}", headers: headers

        expect(response).to have_http_status(:ok), "GET one of #{resource} answered #{response.status}: #{response.body}"
      end
      get "#{base}/support_tickets/#{ticket.id}/messages", headers: headers
      expect(response).to have_http_status(:ok)
    end

    it "can still be changed" do
      records = [workspace.campaigns, workspace.assets, workspace.rss_feeds, workspace.teams, workspace.products,
                 workspace.icps, workspace.industries, workspace.tracked_profiles, workspace.amplification_posts,
                 workspace.workspace_invitations, workspace.point_redemptions].flat_map(&:to_a)
      records += SupportTicketMessage.all.to_a

      expect(records.reject(&:valid?)).to be_empty
    end

    it "still turns a feed's items into assets" do
      feed = workspace.rss_feeds.first
      fetched = { title: "Feed", items: [{ guid: "1", url: "https://example.com/1", title: "One" }] }
      allow(RssFeedService).to receive(:new).and_return(instance_double(RssFeedService, fetch: fetched))

      expect { RssFeedSyncService.new(feed).call }.to change(workspace.assets, :count).by(1)
    end
  end

  describe "DELETE /v1/workspaces/:id" do
    it "deletes a workspace that has follower history" do
      integration = create(:integration, user: owner, workspace: workspace)
      FollowerSnapshot.create!(integration: integration, workspace: workspace,
                               snapshot_date: Date.current, follower_count: 1)

      delete "/v1/workspaces/#{workspace.id}", headers: auth_headers_for(owner)

      expect(response).to have_http_status(:ok)
      expect(Workspace.exists?(workspace.id)).to be(false)
    end
  end

  # Presence is still required of a new record.
  it "does not let a new record be saved without its author" do
    [Campaign, RssFeed, Team, Product, ICP, Industry, TrackedProfile, AmplificationPost,
     WorkspaceInvitation, SupportTicketMessage, PointRedemption].each do |model|
      record = model.new
      record.valid?

      expect(record.errors.attribute_names.map(&:to_s))
        .to include(a_string_matching(/\A(creator|added_by|submitted_by|submitted_by_id|inviter|user)\z/)), model.name
    end
  end
end
