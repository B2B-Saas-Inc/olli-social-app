# frozen_string_literal: true

require "rails_helper"

# The avatar's tools are defined twice: in the registry the chat uses, and in the
# older AvatarTools dispatcher. Both are held to the same behaviour here.
RSpec.shared_examples "the avatar read tools" do
  include_context "with every module on"

  let(:user) { create(:user, display_name: "Ada") }
  let(:workspace) { create(:workspace, owner: user) }
  let(:teammate) { member_of(workspace).tap { |u| u.update!(display_name: "Grace") } }

  describe "get_draft" do
    let(:draft) { create(:draft, workspace: workspace, user: user, content: "Full text") }

    it "returns the whole draft" do
      expect(run("get_draft", draft_id: draft.id)[:draft])
        .to include(id: draft.id, content: "Full text", platform: "linkedin", user: "Ada")
    end

    it "does not return another workspace's draft" do
      other = create(:draft)

      expect { run("get_draft", draft_id: other.id) }
        .to raise_error(ActiveRecord::RecordNotFound, /Couldn't find Draft/)
    end
  end

  describe "get_integrations" do
    def connect(owner, platform, name:, account_type: "personal", **integration_attributes)
      integration = create(:integration, workspace: workspace, user: owner, platform: platform,
                                         access_token: "secret-token", platform_settings: {},
                                         **integration_attributes)
      create(:social_account, workspace: workspace, user: owner, integration: integration,
                              platform_name: platform, account_type: account_type, name: name)
    end

    let!(:mine) { connect(user, "linkedin", name: "Ada's profile") }

    before do
      connect(teammate, "facebook", name: "Grace's profile")
      connect(teammate, "instagram", name: "Company page", account_type: "organization")
    end

    def accounts_by_platform(result)
      result[:integrations].to_h { |i| [i[:platform], i[:accounts].map { |a| a[:name] }] }
    end

    it "names only the accounts the user may publish as" do
      result = run("get_integrations")

      # Ada owns the workspace, so company pages are included.
      expect(accounts_by_platform(result))
        .to eq("facebook" => [], "instagram" => ["Company page"], "linkedin" => ["Ada's profile"])
      expect(result[:total]).to eq(3)
      expect(result.to_s).not_to include("secret-token", "Grace's profile")
    end

    it "hides company pages from a member who is not an admin" do
      member = member_of(workspace)

      expect(accounts_by_platform(run("get_integrations", as: member)).values.flatten).to be_empty
    end

    it "gives the id to publish with and the connection's state" do
      integration = run("get_integrations", platform: "linkedin")[:integrations].sole

      expect(integration).to include(id: mine.integration_id, status: "active", last_synced_at: nil)
      expect(integration[:accounts].sole)
        .to include(social_account_id: mine.id, account_type: "personal", connected: true)
    end

    %w[facebook instagram].each do |platform|
      it "filters by #{platform}" do
        expect(run("get_integrations", platform: platform)[:integrations].pluck(:platform)).to eq([platform])
      end
    end

    it "offers every platform an integration can have as a filter" do
      expect(parameters("get_integrations").dig(:platform, :enum)).to eq(Integration::PLATFORMS)
    end

    it "lists accounts for a LinkedIn connection made before social accounts existed" do
      member = member_of(workspace)
      create(:integration, workspace: workspace, user: member, platform: "linkedin",
                           platform_settings: { "linkedin_user_id" => "li-1", "display_name" => "Old connection" })

      names = run("get_integrations", as: member, platform: "linkedin")[:integrations]
              .flat_map { |i| i[:accounts].map { |a| a[:name] } }

      expect(names).to eq(["Old connection"])
    end
  end

  describe "get_assets" do
    let!(:photo) { image_asset(workspace, user) }
    let!(:link) do
      workspace.assets.create!(name: "article", asset_type: :link, url: "https://example.com/a",
                               uploaded_by_id: user.id, created_at: 1.day.ago)
    end

    before { image_asset(create(:workspace), user) }

    it "lists the workspace's assets with what is needed to attach one" do
      result = run("get_assets")

      expect(result[:total]).to eq(2)
      expect(result[:assets].pluck(:id)).to eq([photo.id, link.id])
      expect(result[:assets].first)
        .to include(name: "photo", asset_type: "image", file_format: "image/jpeg", has_file: true,
                    file_size_bytes: photo.file.blob.byte_size, uploaded_by: "Ada")
      expect(result[:assets].last).to include(has_file: false, file_format: nil, url: "https://example.com/a")
    end

    it "filters by type and limits" do
      expect(run("get_assets", type: "link")[:assets].pluck(:id)).to eq([link.id])
      expect(run("get_assets", limit: 1)).to include(total: 1)
    end
  end

  describe "get_icps" do
    before do
      ICP.create!(workspace: workspace, name: "Founders", description: "Early stage",
                  criteria: { "company_size" => "1-10" }, created_by_id: user.id)
      ICP.create!(workspace: workspace, name: "Buyers", created_by_id: user.id)
    end

    it "lists profiles by name with their criteria" do
      result = run("get_icps")

      expect(result[:icps].pluck(:name)).to eq(%w[Buyers Founders])
      expect(result[:icps].last).to include(criteria: { "company_size" => "1-10" }, campaigns_count: 0)
    end

    it "searches by name" do
      expect(run("get_icps", search: "found")).to include(total: 1)
    end
  end

  describe "get_products" do
    before do
      Product.create!(workspace: workspace, name: "Engine", metadata: { "url" => "https://example.com" },
                      created_by_id: user.id)
    end

    it "lists products with their metadata" do
      expect(run("get_products", search: "eng")[:products].sole)
        .to include(name: "Engine", metadata: { "url" => "https://example.com" })
    end
  end

  describe "get_compose_prompts" do
    before do
      ComposePrompt.create!(title: "Built in", body: "b", is_system: true, position: 1)
      ComposePrompt.create!(workspace: workspace, title: "Ours", body: "Write about {{topic}}",
                            variables: ["topic"], position: 2)
      ComposePrompt.create!(workspace: create(:workspace), title: "Theirs", body: "b")
      campaign = workspace.campaigns.create!(title: "Launch", created_by_id: user.id)
      ComposePrompt.create!(workspace: workspace, campaign: campaign, title: "Campaign only", body: "b")
    end

    it "lists the built-in prompts and the workspace's general ones" do
      result = run("get_compose_prompts")

      expect(result[:compose_prompts].pluck(:title)).to eq(["Built in", "Ours"])
      expect(result[:compose_prompts].last)
        .to include(category: "custom", body: "Write about {{topic}}", variables: ["topic"], is_system: false)
    end
  end

  describe "get_leaderboard" do
    before do
      create(:draft, workspace: workspace, user: user)
      create(:calendar_event, workspace: workspace, user: teammate, status: :published,
                              linkedin_metrics: { "likes" => 4, "comments" => 2, "shares" => 1 })
      # Scores come from the points ledger; the factory's post skips the publisher.
      Points::Reconcile.new(workspace).call
    end

    it "ranks members with the leaderboard endpoint's scoring" do
      result = run("get_leaderboard")

      expect(result).to include(period: "month", total_participants: 2)
      expect(result[:leaderboard]).to eq(
        [{ rank: 1, user_name: "Grace", total_points: 14, posts_published: 1, total_engagement: 7,
           linkedin_impressions: 0, amplification_actions: 0 },
         { rank: 2, user_name: "Ada", total_points: 1, posts_published: 0, total_engagement: 0,
           linkedin_impressions: 0, amplification_actions: 0 }]
      )
    end

    %w[week quarter all_time].each do |period|
      it "accepts the #{period} period" do
        expect(run("get_leaderboard", period: period)[:leaderboard].first).to include(user_name: "Grace")
      end
    end

    it "limits to a team" do
      team = Team.create!(workspace: workspace, name: "Growth", created_by_id: user.id)
      team.team_memberships.create!(user: user)

      expect(run("get_leaderboard", team_id: team.id, limit: 5)[:leaderboard].pluck(:user_name)).to eq(["Ada"])
    end

    it "does not read another workspace's team" do
      other = create(:workspace)
      team = Team.create!(workspace: other, name: "Theirs", created_by_id: other.owner_id)

      expect { run("get_leaderboard", team_id: team.id) }
        .to raise_error(ActiveRecord::RecordNotFound, /Couldn't find Team/)
    end

    it "stays closed while the leaderboard module is off" do
      FeatureFlagOverride.create!(workspace: workspace, flag_name: "leaderboard", enabled: false)

      expect(run("get_leaderboard")).to eq(success: false, errors: ["The leaderboard is not enabled for this workspace."])
    end
  end

  describe "get_onboarding_status" do
    it "reports the starting steps without creating a record" do
      expect { expect(run("get_onboarding_status")).to include(completed: false, progress_percentage: 0, checklist: []) }
        .not_to change(OnboardingState, :count)
      expect(run("get_onboarding_status", as: teammate)).to include(progress_percentage: 20)
    end

    it "reports the user's own progress and checklist" do
      create(:onboarding_state, workspace: workspace, user: user).complete_step!("profile_complete")
      ChecklistItem.create!(workspace: workspace, user: user, item_key: "connect_linkedin")
      ChecklistItem.create!(workspace: workspace, user: teammate, item_key: "someone_elses")

      result = run("get_onboarding_status")

      expect(result[:progress_percentage]).to eq(20)
      expect(result[:steps]).to include("profile_complete" => true)
      expect(result[:checklist]).to eq([{ item_key: "connect_linkedin", completed: false, completed_at: nil }])
    end
  end
end

RSpec.describe Ai::AvatarToolRegistry, "#all_tools" do
  it_behaves_like "the avatar read tools" do
    def run(name, as: user, **args)
      described_class.registry_for(user: as, workspace: workspace).find(name.to_sym).call(args)
    end

    def parameters(name)
      schemas = described_class.schema_definitions.pluck(:function)
      schemas.find { |f| f[:name].to_s == name }.dig(:parameters, :properties)
    end
  end

  describe Ai::AvatarTools do
    it_behaves_like "the avatar read tools" do
      # This dispatcher turns exceptions into an error result.
      def run(name, as: user, **args)
        result = described_class.new(user: as, workspace: workspace).execute(name, args.stringify_keys)
        raise ActiveRecord::RecordNotFound, result[:error] if result[:error]

        result
      end

      def parameters(name)
        schemas = described_class.new(user: user, workspace: workspace).tool_definitions
        schemas.find { |d| d[:name] == name }.dig(:parameters, :properties)
      end
    end
  end
end
