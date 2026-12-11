# frozen_string_literal: true

require "rails_helper"

# The avatar's Feed tools (spec 13.3) refuse and allow what /feed_items does,
# through the same Feed::Items and FeedItemPolicy.
RSpec.describe Ai::AvatarToolRegistry, "#feed_tools" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }

  before do
    allow_any_instance_of(LinkPreview).to receive(:read) do |_preview, url| # rubocop:disable RSpec/AnyInstance
      LinkPreview::Result.new(url: url, canonical_url: url, title: "The story", site_name: "News Example")
    end
  end

  def run_tool(name, as: admin, **args)
    described_class.registry_for(user: as, workspace: workspace).find(name).call(args)
  end

  it "registers the Feed tools in the schema the MCP reads, at schema 3.7.0 or later" do
    names = described_class.schema_definitions.map { |tool| tool.dig(:function, :name).to_s }

    expect(names).to include("get_feed_items", "get_feed_approvals", "preview_link", "clip_to_feed",
                             "get_feed_item", "approve_feed_item", "dismiss_feed_item", "restore_feed_item",
                             "pin_feed_item", "get_feed_settings", "update_feed_settings")
    expect(Gem::Version.new(described_class::SCHEMA_VERSION)).to be >= Gem::Version.new("3.7.0")
  end

  it "keeps a member's clip waiting and approves an admin's, as the endpoint does" do
    waiting = run_tool("clip_to_feed", as: member, url: "https://news.example/a", note: "For sales")
    approved = run_tool("clip_to_feed", url: "https://news.example/b")

    expect(waiting).to include(success: true)
    expect(waiting.dig(:feed_item, :status)).to eq("pending")
    expect(approved.dig(:feed_item, :status)).to eq("approved")
  end

  it "refuses a duplicate, naming the existing item" do
    first = run_tool("clip_to_feed", url: "https://news.example/a")
    result = run_tool("clip_to_feed", as: member, url: "https://news.example/a?utm_source=x")

    expect(result).to include(success: false, code: "duplicate", existing_item_id: first.dig(:feed_item, :id))
  end

  it "lets only admins approve and pin" do
    id = run_tool("clip_to_feed", as: member, url: "https://news.example/a").dig(:feed_item, :id)

    expect(run_tool("approve_feed_item", as: member, feed_item_id: id)).to include(success: false)
    expect(run_tool("approve_feed_item", feed_item_id: id).dig(:feed_item, :status)).to eq("approved")
    expect(run_tool("pin_feed_item", as: member, feed_item_id: id)).to include(success: false)
    expect(run_tool("pin_feed_item", feed_item_id: id).dig(:feed_item, :pinned)).to be(true)
    expect(run_tool("pin_feed_item", feed_item_id: id, pinned: false).dig(:feed_item, :pinned)).to be(false)
  end

  it "lets the clipper withdraw their own waiting clip" do
    id = run_tool("clip_to_feed", as: member, url: "https://news.example/b").dig(:feed_item, :id)
    expect(run_tool("dismiss_feed_item", as: member, feed_item_id: id).dig(:feed_item, :status)).to eq("dismissed")
  end

  it "reads one item as the endpoint allows, and lets only admins restore a dismissed one" do
    id = run_tool("clip_to_feed", as: member, url: "https://news.example/a").dig(:feed_item, :id)

    expect(run_tool("get_feed_item", as: member, feed_item_id: id).dig(:feed_item, :url)).to eq("https://news.example/a")
    expect(run_tool("get_feed_item", as: member_of(workspace), feed_item_id: id)).to include(success: false)

    run_tool("dismiss_feed_item", feed_item_id: id)
    expect(run_tool("restore_feed_item", as: member, feed_item_id: id)).to include(success: false)
    expect(run_tool("restore_feed_item", feed_item_id: id).dig(:feed_item, :status)).to eq("approved")
    expect(run_tool("restore_feed_item", feed_item_id: id)).to include(success: false, error: "Only a dismissed item can be restored.")
  end

  it "lets only admins change the settings, one key at a time" do
    expect(run_tool("update_feed_settings", as: member, hold_rss_items: false)).to include(success: false)
    expect(run_tool("update_feed_settings")).to include(success: false)

    result = run_tool("update_feed_settings", hold_rss_items: false)
    expect(result[:settings]).to eq(approve_company_posts: true, hold_member_posts: true, hold_rss_items: false)
  end

  it "shows members only their own waiting clips" do
    run_tool("clip_to_feed", as: member, url: "https://news.example/mine")
    run_tool("clip_to_feed", as: member_of(workspace), url: "https://news.example/theirs")

    expect(run_tool("get_feed_approvals")[:total]).to eq(2)
    expect(run_tool("get_feed_approvals", as: member)[:feed_items].pluck(:url)).to eq(["https://news.example/mine"])
  end

  it "previews a link without saving it, and reads the settings" do
    expect(run_tool("preview_link", url: "https://news.example/a")).to include(title: "The story", already_in_feed: false)
    expect(FeedItem.count).to eq(0)
    expect(run_tool("get_feed_settings")).to eq(approve_company_posts: true, hold_member_posts: true, hold_rss_items: true)
  end

  it "refuses everything when the Feed module is off, with the endpoint's code" do
    allow(FeatureFlagService).to receive(:evaluate).and_return({})

    expect(run_tool("get_feed_items")).to include(success: false, code: "module_disabled")
    expect(run_tool("clip_to_feed", url: "https://news.example/a")).to include(code: "module_disabled")
  end

  it "puts the open approvals count in the avatar's context" do
    run_tool("clip_to_feed", as: member, url: "https://news.example/a")

    context = Ai::WorkspaceContextEnricher.new(user: admin, workspace: workspace).build_context

    expect(context).to include("Open approvals: 1 item waiting for approval")
  end
end
