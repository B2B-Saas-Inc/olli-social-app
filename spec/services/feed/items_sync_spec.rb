# frozen_string_literal: true

require "rails_helper"

# Synced items (spec 12.1): company posts arrive approved, members' posts and
# RSS items wait, unless the workspace's settings say otherwise.
RSpec.describe Feed::Items do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:service) { described_class.new(workspace: workspace) }

  def published_on(account_type)
    account = create(:social_account, workspace: workspace, user: member, account_type: account_type)
    create(:calendar_event, workspace: workspace, user: member, social_account: account, status: :published,
                            content: "We shipped it.", external_post_url: "https://www.linkedin.com/feed/update/#{SecureRandom.hex(4)}")
  end

  it "approves a company page post at once" do
    item = service.sync_post!(published_on("organization"))
    expect(item).to have_attributes(source_type: "company_post", status: "approved", body_text: "We shipped it.")
  end

  it "keeps a member's own post waiting" do
    item = service.sync_post!(published_on("personal"))
    expect(item).to have_attributes(source_type: "member_post", status: "pending", submitted_by: member)
  end

  it "follows the settings" do
    Feed::Settings.new(workspace).update!(approve_company_posts: false, hold_member_posts: false)

    expect(service.sync_post!(published_on("organization")).status).to eq("pending")
    expect(service.sync_post!(published_on("personal")).status).to eq("approved")
  end

  it "adds each post once, and none that is not live" do
    event = published_on("organization")
    service.sync_post!(event)
    expect(service.sync_post!(event)).to be_nil

    event.update_columns(status: CalendarEvent.statuses[:scheduled])
    expect(described_class.new(workspace: workspace).sync_post!(event)).to be_nil
    expect(workspace.feed_items.count).to eq(1)
  end

  describe "RSS items" do
    let(:feed) { workspace.rss_feeds.create!(url: "https://blog.example/feed", creator: workspace.owner, name: "Our blog") }

    def rss_item(url = "https://blog.example/#{SecureRandom.hex(3)}")
      workspace.rss_feed_items.create!(rss_feed: feed, guid: SecureRandom.uuid, url: url, title: "Post",
                                       og_image_url: "https://blog.example/cover.png")
    end

    it "keeps a new item waiting, unless the hold setting is off" do
      expect(service.sync_rss!(rss_item)).to have_attributes(source_type: "rss_item", status: "pending", site_name: "Our blog")

      Feed::Settings.new(workspace).update!(hold_rss_items: false)
      expect(described_class.new(workspace: workspace).sync_rss!(rss_item).status).to eq("approved")
    end

    it "skips a link the feed already has" do
      service.sync_rss!(rss_item("https://blog.example/same"))
      expect(service.sync_rss!(rss_item("https://blog.example/same/?utm_source=rss"))).to be_nil
    end

    it "is called when RSS sync stores a new item" do
      fetched = { title: "Blog", items: [{ guid: "g1", url: "https://blog.example/new", title: "New" }] }
      allow_any_instance_of(RssFeedService).to receive(:fetch).and_return(fetched) # rubocop:disable RSpec/AnyInstance

      RssFeedSyncService.new(feed).call

      expect(workspace.feed_items.sole).to have_attributes(source_type: "rss_item", url: "https://blog.example/new")
    end

    # Items stored before the Feed shipped never reached it (only new items
    # were added); the next sync adds this week's, never a dismissed one.
    it "adds a recent item stored before the Feed, but not an old or dismissed one" do
      recent = rss_item("https://blog.example/recent").tap { |item| item.update!(published_at: 2.days.ago) }
      old = rss_item("https://blog.example/old").tap { |item| item.update!(published_at: 3.weeks.ago) }
      dismissed = rss_item("https://blog.example/dismissed").tap { |item| item.update!(published_at: 1.day.ago) }
      service.sync_rss!(dismissed).update!(status: "dismissed", dismissed_at: Time.current)
      fetched = { title: "Blog", items: [recent, old, dismissed].map { |item| { guid: item.guid, url: item.url, title: "Post" } } }
      allow_any_instance_of(RssFeedService).to receive(:fetch).and_return(fetched) # rubocop:disable RSpec/AnyInstance

      2.times { RssFeedSyncService.new(feed).call }

      expect(workspace.feed_items.where(source_type: "rss_item").pluck(:url, :status))
        .to contain_exactly(["https://blog.example/recent", "pending"], ["https://blog.example/dismissed", "dismissed"])
    end
  end

  it "adds a post to the feed once the publisher records it as live" do
    event = published_on("organization")
    expect { Feed::SyncPostJob.perform_now(event.id) }.to change(workspace.feed_items, :count).by(1)
  end
end
