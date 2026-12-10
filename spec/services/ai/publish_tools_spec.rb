# frozen_string_literal: true

require "rails_helper"

# The avatar's publish tools are defined twice, in the registry the chat uses and
# in the older AvatarTools dispatcher. Both must behave the same.
RSpec.shared_examples "the avatar publish tools" do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  include_context "with an assistant chat"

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

  %w[linkedin twitter facebook instagram].each do |platform|
    context "with one #{platform} account" do
      let!(:account) { account_for(user, platform: platform, name: "Ada") }
      let(:media) { platform == "instagram" ? { media_asset_id: image.id } : {} }

      def expect_prepared(result, account)
        expect(result).to include(success: true, published: false, confirmation_required: true)
        expect(result[:account]).to include(social_account_id: account.id, name: "Ada", platform: account.platform)
        expect(workspace.calendar_events.count).to eq(0)
        expect(PublishSocialPostJob).not_to have_been_enqueued
        expect(show_preview).to include("Ada (#{Social::PostRules::NAMES.fetch(account.platform)} personal profile)",
                                        content)
      end

      def expect_queued(result, account)
        event = workspace.calendar_events.sole
        expect(result).to include(success: true, calendar_event: { id: event.id, status: "publishing" })
        expect(result[:account]).to include(social_account_id: account.id, name: "Ada", platform: account.platform)
        expect(result[:message]).to include("Ada (#{Social::PostRules::NAMES.fetch(account.platform)} personal profile)")
        expect(event).to have_attributes(social_account: account, user: user, content: content)
        expect(PublishSocialPostJob).to have_been_enqueued.with(event.id)
      end

      it "publishes a draft to it once the user confirms" do
        draft = draft_for(platform)

        prepared = run_tool(:publish_draft, draft_id: draft.id, **media)

        expect(prepared[:draft_id]).to eq(draft.id)
        expect_prepared(prepared, account)

        result = confirm

        expect_queued(result, account)
        expect(result[:draft_id]).to eq(draft.id)
      end

      it "writes a post and publishes it once the user confirms" do
        expect_prepared(run_tool(:linkedin_direct_post, content: content, platform: platform, **media), account)

        expect_queued(confirm("Yes, publish it."), account)
      end
    end
  end

  it "posts to LinkedIn when no platform is given, never to another network" do
    account_for(user, platform: "twitter")

    result = run_tool(:linkedin_direct_post, content: content)

    expect(result[:error]).to include("no LinkedIn account")
    expect_nothing_published(result)
  end

  %w[threads bluesky youtube].each do |platform|
    it "leaves #{platform} publishing to the web composer" do
      account = account_for(user, platform: platform)
      expect_nothing_published(run_tool(:linkedin_direct_post, content: content, platform: platform))
      expect_nothing_published(run_tool(:publish_draft, draft_id: draft_for(nil).id, social_account_id: account.id))
    end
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
      prepared = run_tool(:publish_draft, draft_id: draft_for("linkedin").id, social_account_id: page.id)
      show_preview

      result = confirm

      expect(prepared[:message]).to include("Analytical Engines (LinkedIn company account)")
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

    expect(result[:details]).to include(include("Instagram posts need a JPEG image or a video."))
    expect_nothing_published(result)
  end

  it "publishes several images, in the order given, once the user confirms" do
    account_for(user, platform: "instagram", name: "Ada")
    images = Array.new(3) { image }

    prepared = run_tool(:linkedin_direct_post, content: content, platform: "instagram", media_asset_ids: images.map(&:id))

    expect(prepared).to include(success: true, confirmation_required: true)
    expect(show_preview).to include("3 images, in this order")
    confirm

    expect(workspace.calendar_events.sole.media_items.pluck("asset_id")).to eq(images.map(&:id))
  end

  it "refuses more images than the network takes" do
    account_for(user, platform: "facebook")

    result = run_tool(:linkedin_direct_post, content: content, platform: "facebook", media_asset_ids: Array.new(11) { image.id })

    expect(result[:details]).to include(include("Facebook takes up to 10 images in one post; this post has 11."))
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

  describe "confirmation" do
    let!(:account) { account_for(user, name: "Ada") }

    def prepare(text = content, **)
      run_tool(:linkedin_direct_post, content: text, **)
    end

    def expect_refused(result, reason)
      expect(result[:error]).to include(reason)
      expect_nothing_published(result)
    end

    it "does not publish in the turn that prepared the post" do
      prepare
      show_preview

      expect_refused(run_tool(:confirm_publish), "has not seen this post")
    end

    it "keeps the post waiting after an early attempt" do
      prepare
      run_tool(:confirm_publish)
      show_preview

      expect(confirm).to include(success: true)
    end

    it "does not publish a post the user was never shown" do
      prepare

      expect_refused(confirm, "no longer current")
    end

    it "does not publish when the reply is not a confirmation, and drops the post" do
      prepare
      show_preview

      expect_refused(confirm("No, don't publish it yet"), "not a confirmation")
      expect_refused(confirm, "nothing waiting")
    end

    it "only accepts the very next message" do
      prepare
      show_preview
      say("How did last week go?")

      expect_refused(confirm, "no longer current")
    end

    it "expires" do
      prepare
      show_preview

      travel(31.minutes) { expect_refused(confirm, "expired") }
    end

    it "publishes once" do
      prepare
      show_preview
      confirm

      expect(run_tool(:confirm_publish)[:error]).to include("nothing waiting")
      expect(workspace.calendar_events.count).to eq(1)
    end

    it "does not publish when there is nothing prepared" do
      expect_refused(confirm, "nothing waiting")
    end

    it "does not carry over to another conversation" do
      prepare
      show_preview
      other = create(:ai_conversation, workspace: workspace, user: user)
      reply = other.ai_messages.create!(role: "user", content: "publish")

      result = Ai::SocialPublishing.new(workspace: workspace, user: user, conversation: other, turn: reply)
                                   .confirm_publish

      expect_refused(result, "nothing waiting")
    end

    it "sends exactly the text that was shown, even after the draft changes" do
      draft = draft_for("linkedin")
      run_tool(:publish_draft, draft_id: draft.id)
      show_preview
      draft.update!(content: "Rewritten since")

      confirm

      expect(workspace.calendar_events.sole.content).to eq(content)
    end

    it "shows text containing backticks literally" do
      prepare("Run ```make``` today")

      expect(show_preview).to include("````text\nRun ```make``` today\n````")
    end

    it "checks the account again when sending" do
      prepare
      show_preview
      account.integration.update!(status: :error)

      expect_refused(confirm, "is disconnected")
    end

    it "sends every post prepared in the same turn" do
      account_for(user, platform: "twitter", name: "Ada on X")
      prepare
      prepare(content, platform: "twitter")

      expect(show_preview).to include("LinkedIn personal profile", "X personal profile", "publish** to send them all")
      expect(confirm("publish them")).to include(success: true)
      expect(workspace.calendar_events.pluck(:platform)).to contain_exactly("linkedin", "twitter")
    end

    it "refuses to prepare the same text for two X accounts" do
      first = account_for(user, platform: "twitter", name: "Ada on X")
      second = account_for(user, platform: "twitter", name: "Engines on X")
      prepare(content, platform: "twitter", social_account_id: first.id)

      result = prepare(content.upcase, platform: "twitter", social_account_id: second.id)

      expect(result[:error]).to include("more than one account")
    end

    it "refuses to reschedule a publishing event" do
      event = create(:calendar_event, workspace: workspace, user: user, social_account: account, content: content)

      result = run_tool(:update_calendar_event, event_id: event.id, scheduled_for: 1.minute.ago.iso8601)

      expect(result[:error]).to include("publishes automatically")
      expect(event.reload.scheduled_for).to be > Time.current
    end
  end

  it "finds a LinkedIn connection made before social accounts existed" do
    create(:integration, workspace: workspace, user: user, platform: "linkedin", access_token: "token",
                         platform_settings: { "linkedin_user_id" => "abc", "display_name" => "Ada" })

    result = run_tool(:linkedin_direct_post, content: content)

    expect(result).to include(success: true, confirmation_required: true)
    expect(result[:account]).to include(name: "Ada", account_type: "personal")
  end
end

RSpec.describe Ai::AvatarToolRegistry, :x_on_plan do
  it_behaves_like "the avatar publish tools" do
    def run_tool(name, **args)
      described_class.registry_for(user: user, workspace: workspace, conversation: conversation, turn: turn)
                     .find(name).call(args)
    end
  end

  it "holds no new text for a scheduled post without a conversation to confirm in" do
    workspace = create(:workspace)
    user = member_of(workspace)
    account = create(:social_account, workspace: workspace, user: user)
    event = create(:calendar_event, workspace: workspace, user: user, social_account: account, content: "First")
    registry = described_class.registry_for(user: user, workspace: workspace)

    result = registry.find(:update_calendar_event).call({ event_id: event.id, content: "Second" })

    expect(result[:error]).to include("needs a chat conversation")
    expect(event.reload.content).to eq("First")
  end

  it "prepares nothing without a conversation to confirm in" do
    workspace = create(:workspace)
    user = member_of(workspace)
    create(:social_account, workspace: workspace, user: user)
    registry = described_class.registry_for(user: user, workspace: workspace)

    results = [registry.find(:linkedin_direct_post).call({ content: "Hello" }), registry.find(:confirm_publish).call({})]

    expect(results.pluck(:error)).to all(include("needs a chat conversation"))
    expect(workspace.calendar_events.count).to eq(0)
  end

  it "advertises the account parameter and assistant-supported networks" do
    schemas = described_class.schema_definitions.to_h { |tool| [tool[:function][:name], tool[:function][:parameters]] }

    expect(schemas["publish_draft"][:properties].keys).to eq(%i[draft_id social_account_id media_asset_id media_asset_ids])
    expect(schemas["linkedin_direct_post"][:properties][:platform][:enum]).to eq(%w[linkedin twitter facebook instagram])
  end

  describe Ai::AvatarTools do
    it_behaves_like "the avatar publish tools" do
      def run_tool(name, **args)
        described_class.new(user: user, workspace: workspace, conversation: conversation, turn: turn)
                       .execute(name.to_s, args.stringify_keys)
      end
    end
  end
end
