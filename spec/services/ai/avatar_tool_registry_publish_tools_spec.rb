# frozen_string_literal: true

require "rails_helper"

# What the avatar's publish tools do with the 2026-12-08 features: X only on
# plans with x_publishing, the size of a video that fits each network, and
# @mention tags shown as each network will show them.
RSpec.describe Ai::AvatarToolRegistry, "#publish_tools" do
  include ActiveJob::TestHelper

  include_context "with an assistant chat"

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }

  def run_tool(name, **args)
    described_class.registry_for(user: user, workspace: workspace, conversation: conversation, turn: turn)
                   .find(name).call(args)
  end

  def account_for(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, name: "Ada", **attributes)
  end

  def expect_x_refusal(result)
    expect(result).to include(success: false, error: Social::XAccess::MESSAGE, feature: "x_publishing",
                              upgrade_url: "/billing")
    expect(publishing.preview_notice).to be_nil
  end

  context "with the Free plan" do
    let!(:x_account) { account_for("twitter") }

    it "refuses to prepare a post to X, before choosing an account" do
      expect_x_refusal(run_tool(:linkedin_direct_post, content: "Hello X", platform: "twitter"))
    end

    it "refuses an X account named directly" do
      draft = workspace.drafts.create!(user: user, content: "Draft", platform: nil)

      expect_x_refusal(run_tool(:publish_draft, draft_id: draft.id, social_account_id: x_account.id))
    end

    it "refuses a draft written for X" do
      draft = workspace.drafts.create!(user: user, content: "Draft", platform: "twitter")

      expect_x_refusal(run_tool(:publish_draft, draft_id: draft.id))
    end

    it "leaves X accounts out of the choices for a draft that names no network" do
      linkedin = account_for("linkedin")
      draft = workspace.drafts.create!(user: user, content: "Draft", platform: nil)

      result = run_tool(:publish_draft, draft_id: draft.id)

      expect(result).to include(success: true, confirmation_required: true)
      expect(result[:account]).to include(social_account_id: linkedin.id)
    end
  end

  context "with the Team plan" do
    before { put_on_plan(workspace, "team") }

    let!(:x_account) { account_for("twitter") }

    it "prepares a post to X" do
      result = run_tool(:linkedin_direct_post, content: "Hello X", platform: "twitter")

      expect(result).to include(success: true, confirmation_required: true)
      expect(result[:account]).to include(social_account_id: x_account.id)
    end

    it "shows a tag as the X handle it will be sent as" do
      ada = create(:mention_profile, workspace: workspace, name: "Ada Lovelace", twitter_handle: "ada")

      run_tool(:linkedin_direct_post, content: "Thanks #{Mentions::Renderer.token(ada)}!", platform: "twitter")

      notice = show_preview
      expect(notice).to include("Thanks @ada!")
      expect(notice).not_to include("mention:")
    end
  end

  describe "video sizes" do
    def sized(width, height)
      video_asset(workspace, user).tap { |asset| asset.file.blob.update!(metadata: { "width" => width, "height" => height }) }
    end

    it "sends the size that fits the network when given the main video" do
      wide = sized(1920, 1080)
      square = sized(1080, 1080)
      Assets::SizeGroup.new(wide).merge([square])
      account_for("linkedin")

      result = run_tool(:linkedin_direct_post, content: "Launch film", media_asset_id: wide.id)

      expect(result).to include(success: true)
      expect(result.dig(:preview, :media_asset, :id)).to eq(square.id)
    end
  end
end
