# frozen_string_literal: true

require "rails_helper"

# The avatar's publish tools are defined twice, in the registry the chat uses and
# in the older AvatarTools dispatcher. Both must behave the same.
RSpec.shared_examples "the avatar publish tools" do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:colleague) { member_of(workspace) }
  let(:content) { "Shipping notes for this week" }

  def account_for(owner, platform: "linkedin", **attributes)
    create(:social_account, workspace: workspace, user: owner, platform_name: platform, **attributes)
  end

  def draft_for(platform)
    workspace.drafts.create!(user: user, content: content, platform: platform)
  end

  def image
    image_asset(workspace, user)
  end

  def expect_nothing_published(result)
    expect(result).to include(success: false)
    expect(workspace.calendar_events.count).to eq(0)
    expect(PublishSocialPostJob).not_to have_been_enqueued
  end

  SocialAccount::PLATFORMS.each do |platform|
    context "with one #{platform} account" do
      let!(:account) { account_for(user, platform: platform, name: "Ada") }
      let(:media) { platform == "instagram" ? { media_asset_id: image.id } : {} }

      def expect_queued(result, account)
        event = workspace.calendar_events.sole
        expect(result).to include(success: true, calendar_event: { id: event.id, status: "publishing" })
        expect(result[:account]).to include(social_account_id: account.id, name: "Ada", platform: account.platform)
        expect(result[:message]).to include("Ada (#{Social::PostRules::NAMES.fetch(account.platform)} personal profile)")
        expect(event).to have_attributes(social_account: account, user: user, content: content)
        expect(PublishSocialPostJob).to have_been_enqueued.with(event.id)
      end

      it "publishes a draft to it" do
        draft = draft_for(platform)

        result = run_tool(:publish_draft, draft_id: draft.id, **media)

        expect_queued(result, account)
        expect(result[:draft_id]).to eq(draft.id)
      end

      it "writes and publishes a post to it" do
        result = run_tool(:linkedin_direct_post, content: content, platform: platform, **media)

        expect_queued(result, account)
      end
    end
  end

  it "posts to LinkedIn when no platform is given, never to another network" do
    account_for(user, platform: "twitter")

    result = run_tool(:linkedin_direct_post, content: content)

    expect(result[:error]).to include("no LinkedIn account")
    expect_nothing_published(result)
  end

  it "reports a missing account" do
    result = run_tool(:publish_draft, draft_id: draft_for("facebook").id)

    expect(result).to include(error: include("no Facebook account"), available_accounts: [])
    expect_nothing_published(result)
  end

  context "with a colleague's personal profile" do
    let!(:theirs) { account_for(colleague, name: "Grace") }

    it "does not fall back to it" do
      result = run_tool(:linkedin_direct_post, content: content)

      expect(result[:available_accounts]).to eq([])
      expect_nothing_published(result)
    end

    it "refuses it by id, even for a draft, without naming its owner" do
      account_for(user)

      result = run_tool(:publish_draft, draft_id: draft_for("linkedin").id, social_account_id: theirs.id)

      expect(result[:error]).to include("not one of the LinkedIn accounts you can publish to")
      expect(result.to_s).not_to include("Grace")
      expect_nothing_published(result)
    end

    it "refuses it to a workspace admin" do
      user.workspace_memberships.find_by!(workspace: workspace).update!(role: :admin)

      result = run_tool(:linkedin_direct_post, content: content, social_account_id: theirs.id)

      expect_nothing_published(result)
    end
  end

  context "with a personal profile and a company page" do
    let!(:profile) { account_for(user, name: "Ada") }
    let!(:page) { account_for(colleague, name: "Analytical Engines", account_type: "organization") }

    before { user.workspace_memberships.find_by!(workspace: workspace).update!(role: :admin) }

    it "publishes nothing until one is chosen" do
      result = run_tool(:linkedin_direct_post, content: content)

      expect(result[:error]).to include("More than one LinkedIn account")
      expect(result[:available_accounts].pluck(:social_account_id)).to contain_exactly(profile.id, page.id)
      expect_nothing_published(result)
    end

    it "publishes to the chosen one and names it" do
      result = run_tool(:publish_draft, draft_id: draft_for("linkedin").id, social_account_id: page.id)

      expect(result[:message]).to include("Analytical Engines (LinkedIn company account)")
      expect(workspace.calendar_events.sole.social_account).to eq(page)
    end
  end

  it "asks for an account when a draft has no platform and several networks qualify" do
    account_for(user)
    account_for(user, platform: "twitter")

    result = run_tool(:publish_draft, draft_id: draft_for(nil).id)

    expect(result[:available_accounts].pluck(:platform)).to contain_exactly("linkedin", "twitter")
    expect_nothing_published(result)
  end

  it "refuses an account on a different network from the draft" do
    account_for(user)
    other = account_for(user, platform: "twitter")

    result = run_tool(:publish_draft, draft_id: draft_for("linkedin").id, social_account_id: other.id)

    expect_nothing_published(result)
  end

  it "refuses a Slack draft" do
    result = run_tool(:publish_draft, draft_id: draft_for("slack").id)

    expect(result[:error]).to include("Slack")
    expect_nothing_published(result)
  end

  it "refuses a disconnected account" do
    account_for(user, name: "Ada").integration.update!(status: :inactive)

    result = run_tool(:linkedin_direct_post, content: content)

    expect(result[:error]).to include("Ada (LinkedIn personal profile) is disconnected")
    expect_nothing_published(result)
  end

  it "reports what the network would reject" do
    account_for(user, platform: "instagram")

    result = run_tool(:linkedin_direct_post, content: content, platform: "instagram")

    expect(result[:details]).to include(include("Instagram posts need a JPEG image."))
    expect_nothing_published(result)
  end

  it "refuses the replaced parameters instead of ignoring them" do
    account_for(user)

    result = run_tool(:linkedin_direct_post, content: content, author_type: "organization")

    expect(result[:error]).to include("author_type no longer applies")
    expect_nothing_published(result)
  end

  it "does not reach drafts, campaigns or assets in another workspace" do
    account_for(user)
    elsewhere = create(:workspace)
    draft = elsewhere.drafts.create!(user: user, content: content, platform: "linkedin")
    campaign = create(:campaign, workspace: elsewhere)
    asset = image_asset(elsewhere, user)

    results = [
      run_tool(:publish_draft, draft_id: draft.id),
      run_tool(:linkedin_direct_post, content: content, campaign_id: campaign.id),
      run_tool(:linkedin_direct_post, content: content, media_asset_id: asset.id)
    ]

    expect(results.pluck(:error)).to all(include("not found"))
    results.each { |result| expect_nothing_published(result) }
  end

  it "finds a LinkedIn connection made before social accounts existed" do
    create(:integration, workspace: workspace, user: user, platform: "linkedin", access_token: "token",
                         platform_settings: { "linkedin_user_id" => "abc", "display_name" => "Ada" })

    result = run_tool(:linkedin_direct_post, content: content)

    expect(result).to include(success: true)
    expect(result[:account]).to include(name: "Ada", account_type: "personal")
  end
end

RSpec.describe Ai::AvatarToolRegistry do
  it_behaves_like "the avatar publish tools" do
    def run_tool(name, **args)
      described_class.registry_for(user: user, workspace: workspace).find(name).call(args)
    end
  end

  it "advertises the account parameter and every network" do
    schemas = described_class.schema_definitions.to_h { |tool| [tool[:function][:name], tool[:function][:parameters]] }

    expect(schemas["publish_draft"][:properties].keys).to eq(%i[draft_id social_account_id media_asset_id])
    expect(schemas["linkedin_direct_post"][:properties][:platform][:enum]).to eq(SocialAccount::PLATFORMS)
  end

  describe Ai::AvatarTools do
    it_behaves_like "the avatar publish tools" do
      def run_tool(name, **args)
        described_class.new(user: user, workspace: workspace).execute(name.to_s, args.stringify_keys)
      end
    end
  end
end
