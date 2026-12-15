# frozen_string_literal: true

require "rails_helper"

RSpec.describe PostImports::Run do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:graph) { Meta::OAuthService.graph_url }

  def account_for(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
  end

  def import(*platforms)
    platforms.empty? ? described_class.new(workspace).call : described_class.new(workspace, platforms: platforms).call
  end

  def media(id, caption: "Made on Instagram", at: 3.days.ago)
    { id: id, caption: caption, permalink: "https://www.instagram.com/p/#{id}/", timestamp: at.utc.strftime("%Y-%m-%dT%H:%M:%S+0000"),
      media_type: "IMAGE" }
  end

  def stub_instagram_media(account, *pages)
    url = "#{graph}/#{account.external_id}/media"
    pages.each_with_index do |items, index|
      last = index == pages.size - 1
      body = { data: items }
      body[:paging] = { cursors: { after: "page#{index + 1}" }, next: "#{url}?after=page#{index + 1}" } unless last
      query = index.zero? ? hash_excluding("after") : hash_including("after" => "page#{index}")
      stub_request(:get, url).with(query: query).to_return(body: body.to_json)
    end
  end

  describe "Instagram" do
    let(:account) { account_for("instagram", external_id: "ig-1") }

    it "adds the account's recent posts as published calendar posts, across pages" do
      stub_instagram_media(account, [media("m1"), media("m2")], [media("m3", caption: nil, at: 10.days.ago)])

      result = import("instagram")

      expect(result.imported).to eq(3)
      event = workspace.calendar_events.find_by!(external_post_id: "m1")
      expect(event).to have_attributes(
        platform: "instagram", status: "published", social_account_id: account.id, integration_id: account.integration_id,
        user_id: user.id, author_type: "personal", content: "Made on Instagram", title: "Made on Instagram",
        external_post_url: "https://www.instagram.com/p/m1/", imported?: true
      )
      expect(event.published_at).to be_within(1.minute).of(3.days.ago)
      expect(event.scheduled_for).to eq(event.published_at)
      expect(workspace.calendar_events.find_by!(external_post_id: "m3").title).to eq("Instagram post")
    end

    it "stops at posts older than the lookback" do
      stub_instagram_media(account, [media("new"), media("old", at: 100.days.ago)], [media("older", at: 120.days.ago)])

      import("instagram")

      expect(workspace.calendar_events.pluck(:external_post_id)).to eq(["new"])
      expect(a_request(:get, /after=page1/)).not_to have_been_made
    end

    it "imports each post once, and brings an edited caption up to date" do
      stub_instagram_media(account, [media("m1")])
      import("instagram")
      WebMock.reset!
      stub_instagram_media(account, [media("m1", caption: "Edited on Instagram")])

      result = import("instagram")

      expect(result).to have_attributes(imported: 0, updated: 1)
      expect(workspace.calendar_events.where(external_post_id: "m1").count).to eq(1)
      expect(workspace.calendar_events.find_by!(external_post_id: "m1").content).to eq("Edited on Instagram")
    end

    it "never adds or changes a post Olli published" do
      olli = published_post(account, "m1", content: "Written in Olli", title: "Written in Olli")
      stub_instagram_media(account, [media("m1", caption: "Changed on Instagram"), media("m2")])

      result = import("instagram")

      expect(result.imported).to eq(1)
      expect(workspace.calendar_events.where(external_post_id: "m1").pluck(:id)).to eq([olli.id])
      expect(olli.reload).to have_attributes(content: "Written in Olli", imported?: false)
    end

    it "leaves a post made in the last half hour for the next run" do
      stub_instagram_media(account, [media("just-now", at: 5.minutes.ago), media("m1")])

      import("instagram")

      expect(workspace.calendar_events.pluck(:external_post_id)).to eq(["m1"])
    end

    it "keeps going with the other accounts when one is refused" do
      account
      other = account_for("instagram", external_id: "ig-2")
      stub_request(:get, "#{graph}/ig-1/media").with(query: hash_including({}))
                                               .to_return(status: 400, body: { error: { message: "Unsupported get request" } }.to_json)
      stub_instagram_media(other, [media("m9")])
      allow(Rails.error).to receive(:report)

      result = import("instagram")

      expect(result).to have_attributes(imported: 1, failed: 1)
      expect(Rails.error).not_to have_received(:report)
    end

    it "earns no points and tells PostHog nothing" do
      stub_instagram_media(account, [media("m1")])
      allow(PosthogService).to receive(:track_post_published)

      import("instagram")
      Points::Reconcile.new(workspace).call

      expect(PosthogService).not_to have_received(:track_post_published)
      expect(PointEntry.where(workspace_id: workspace.id)).to be_empty
      expect(Points::Ledger.new.post_published(workspace.calendar_events.sole)).to be_nil
    end

    it "adds nothing to the Feed and queues no publish follow-up or Slack message" do
      stub_instagram_media(account, [media("m1")])

      import("instagram")

      expect(workspace.feed_items).to be_empty
      expect(workspace.calendar_events.sole.slack_amplification_id).to be_nil
      [PublishSocialPostJob, Goals::PublishedJob, Feed::SyncPostJob, LinkedinSyncJob, DeliverSlackAmplificationJob].each do |job|
        expect(job).not_to have_been_enqueued
      end
    end

    it "is never picked up for publishing" do
      stub_instagram_media(account, [media("m1")])
      allow(Social::Dispatcher).to receive(:publish_now)

      import("instagram")
      Social::Dispatcher.dispatch_due

      expect(Social::Dispatcher).not_to have_received(:publish_now)
    end
  end

  describe "Facebook" do
    let(:account) do
      account_for("facebook", account_type: "organization", external_id: "page1", access_token: "page-token")
    end

    it "reads the Page's posts with its token and knows a video Olli published by its video id" do
      olli_video = published_post(account, "vid9", external_post_url: "https://www.facebook.com/page1/videos/vid9")
      stub_request(:get, "#{graph}/page1/posts").with(query: hash_including("access_token" => "page-token"))
                                                .to_return(body: { data: [
                                                  { id: "page1_1", message: "Hello", created_time: 2.days.ago.iso8601,
                                                    permalink_url: "https://www.facebook.com/page1/posts/1" },
                                                  { id: "page1_2", message: "Our video", created_time: 3.days.ago.iso8601,
                                                    attachments: { data: [{ media_type: "video_inline", target: { id: "vid9" } }] } }
                                                ] }.to_json)

      expect(import("facebook").imported).to eq(1)
      expect(workspace.calendar_events.where(platform: "facebook").pluck(:external_post_id)).to contain_exactly("page1_1", "vid9")
      expect(olli_video.reload).not_to be_imported
    end

    it "leaves out a company page the workspace does not publish as" do
      account
      account_for("facebook", account_type: "organization", external_id: "page2")
      Social::CompanyPages.new(workspace).choose!("facebook", account)
      stub_request(:get, "#{graph}/page1/posts").with(query: hash_including({})).to_return(body: { data: [] }.to_json)

      import("facebook")

      expect(a_request(:get, %r{/page2/posts})).not_to have_been_made
    end
  end

  describe "Threads" do
    it "reads the profile's posts and leaves reposts out" do
      account_for("threads", external_id: "th-1")
      stub_request(:get, "#{Threads::OAuthService::API}/th-1/threads")
        .with(query: hash_including("access_token" => "token-threads"))
        .to_return(body: { data: [
          { id: "t1", text: "On Threads", permalink: "https://www.threads.net/@me/post/t1", timestamp: 2.days.ago.iso8601,
            media_type: "TEXT_POST" },
          { id: "t2", permalink: "https://www.threads.net/@me/post/t2", timestamp: 2.days.ago.iso8601, media_type: "REPOST_FACADE" }
        ] }.to_json)

      import("threads")

      expect(workspace.calendar_events.pluck(:external_post_id, :content)).to eq([["t1", "On Threads"]])
    end
  end

  describe "Bluesky" do
    it "reads the public author feed and leaves out reposts and other people's posts" do
      did = "did:plc:abc"
      account_for("bluesky", external_id: did)
      own = { uri: "at://#{did}/app.bsky.feed.post/k1", author: { did: did },
              record: { text: "On Bluesky", createdAt: 2.days.ago.iso8601 } }
      reposted = { uri: "at://did:plc:other/app.bsky.feed.post/k2", author: { did: "did:plc:other" },
                   record: { text: "Theirs", createdAt: 2.days.ago.iso8601 } }
      stub_request(:get, "https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed")
        .with(query: hash_including("actor" => did, "filter" => "posts_no_replies"))
        .to_return(body: { feed: [{ post: own }, { post: reposted, reason: { "$type": "app.bsky.feed.defs#reasonRepost" } }] }.to_json)

      import("bluesky")

      event = workspace.calendar_events.sole
      expect(event).to have_attributes(external_post_id: own[:uri], external_post_url: "https://bsky.app/profile/#{did}/post/k1")
    end
  end

  describe "YouTube" do
    it "reads the channel's uploads, keeps the video title and leaves private videos out" do
      account = account_for("youtube", external_id: "chan1")
      account.integration.update!(token_expires_at: 1.hour.from_now)
      uploads = { items: [{ contentDetails: { relatedPlaylists: { uploads: "UU1" } } }] }
      videos = { items: [
        { snippet: { title: "Launch day", description: "<b>Watch</b>" },
          contentDetails: { videoId: "v1", videoPublishedAt: 2.days.ago.iso8601 }, status: { privacyStatus: "public" } },
        { snippet: { title: "Draft" },
          contentDetails: { videoId: "v2", videoPublishedAt: 2.days.ago.iso8601 }, status: { privacyStatus: "private" } }
      ] }
      stub_request(:get, "#{Youtube::OAuthService::API}/channels")
        .with(query: { part: "contentDetails", id: "chan1" }).to_return(body: uploads.to_json)
      stub_request(:get, "#{Youtube::OAuthService::API}/playlistItems")
        .with(query: hash_including("playlistId" => "UU1")).to_return(body: videos.to_json)

      import("youtube")

      expect(workspace.calendar_events.sole).to have_attributes(external_post_id: "v1", title: "Launch day", content: "<b>Watch</b>",
                                                                external_post_url: "https://www.youtube.com/watch?v=v1")
    end
  end

  it "does not read X" do
    account_for("twitter")

    expect(import.imported).to eq(0)
    expect(a_request(:any, /api\.(x|twitter)\.com/)).not_to have_been_made
  end
end
