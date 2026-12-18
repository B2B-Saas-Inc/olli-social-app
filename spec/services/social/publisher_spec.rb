# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::Publisher, :without_signoff, :x_on_plan do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }

  def claimed_event(account, **attributes)
    create(:calendar_event, workspace: workspace, user: user, social_account: account,
                            content: "Hello (world) #launch", status: :publishing, **attributes)
  end

  def account_for(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
  end

  def connected_bluesky_account(did, pds)
    account = account_for("bluesky", external_id: did)
    account.integration.update!(platform_settings: { did: did }, refresh_token: [Bluesky::OAuthService.new.private_pem, "refresh"].to_json,
                                token_expires_at: 1.day.from_now)
    allow(Bluesky::OAuthService).to receive(:discover).with(did).and_return([pds, "renamed.bsky.social"])
    account
  end

  it "reconciles the original Threads container without resending when publication times out" do
    account = account_for("threads", external_id: "123")
    account.integration.update!(platform_settings: { user_id: "123" }, token_expires_at: 40.days.from_now)
    api = Threads::OAuthService::API
    container = stub_request(:post, "#{api}/123/threads").to_return(body: { id: "456" }.to_json)
    stub_request(:get, "#{api}/456").with(query: hash_including("fields" => "status"))
                                    .to_return(body: { status: "FINISHED" }.to_json).then.to_return(body: { status: "PUBLISHED" }.to_json)
    send_post = stub_request(:post, "#{api}/123/threads_publish").to_timeout
    event = claimed_event(account)

    described_class.new(event).call
    expect(event.reload).to have_attributes(status: "failed", publishing_state: { "container_id" => "456", "publish_attempted" => true })
    event.update!(status: :publishing)
    described_class.new(event).call

    expect(event.reload.publish_error).to include("Check the profile")
    expect(container).to have_been_requested.once
    expect(send_post).to have_been_requested.once
  end

  context "with a connected YouTube channel" do
    let(:account) { account_for("youtube", external_id: "channel") }
    let(:api) { Youtube::OAuthService::API }
    let(:upload) { Social::Publishers::Youtube::UPLOAD }
    let(:event) do
      claimed_event(account, media_asset: video_asset(workspace, user, bytes: 10),
                             youtube_options: { made_for_kids: false, thumbnail_asset_id: image_asset(workspace, user).id })
    end

    before do
      account.integration.update!(platform_settings: { channel_id: "channel" }, token_expires_at: 1.day.from_now)
      stub_request(:get, "#{api}/channels").with(query: { mine: "true", part: "snippet" }).to_return(body: '{"items":[{"id":"channel"}]}')
    end

    it "resumes the same session at YouTube's confirmed offset" do
      url = "#{upload}/videos?upload_id=fake"
      start = stub_request(:post, "#{upload}/videos").with(query: { uploadType: "resumable", part: "snippet,status" })
                                                     .to_return(headers: { "Location" => url })
      first = stub_request(:put, url).with(headers: { "Content-Range" => "bytes 0-9/10" }).to_timeout
      probe = stub_request(:put, url).with(headers: { "Content-Range" => "bytes */10" }).to_return(status: 308, headers: { "Range" => "bytes=0-4" })
      finish = stub_request(:put, url).with(headers: { "Content-Range" => "bytes 5-9/10" }).to_return(status: 201, body: '{"id":"abcdefghijk"}')

      described_class.new(event).call
      expect(event.reload).to be_status_failed
      expect(event.publishing_state.fetch("upload_session")).not_to include("upload_id")
      event.update!(status: :publishing)
      described_class.new(event).call
      expect(event.reload).to have_attributes(status: "processing", external_post_id: "abcdefghijk")
      Social::Dispatcher.dispatch_due(now: 20.minutes.from_now)
      expect(event.reload).to be_status_processing
      expect([start, first, probe, finish]).to all(have_been_requested.once)
    end

    it "updates goals, streaks, points and analytics once when processing finishes, however many checks overlap" do
      id = "abcdefghijk"
      event.update!(status: :processing, publishing_state: { video_id: id, poll_started: Time.current.iso8601 })
      video = { id: id, snippet: { channelId: "channel" }, status: { uploadStatus: "processed", privacyStatus: "public" } }
      stub_request(:get, "#{api}/videos").with(query: hash_including(id: id)).to_return(body: { items: [video] }.to_json)
      stub_request(:post, "#{upload}/thumbnails/set").with(query: hash_including(videoId: id)).to_return(body: '{"items":[{}]}')
      allow(PosthogService).to receive(:track_post_published)
      ledger = instance_double(Points::Ledger, post_published: nil)
      allow(Points::Ledger).to receive(:new).and_return(ledger)
      # Two checks that both read the post while it was still processing.
      seen = [CalendarEvent.find(event.id), CalendarEvent.find(event.id)]

      expect { seen.each { |copy| Social::Publishers::Youtube.new(copy).poll } }
        .to have_enqueued_job(Goals::PublishedJob).with(event.id).exactly(:once)
        .and have_enqueued_job(Feed::SyncPostJob).with(event.id).exactly(:once)
      expect(event.reload).to be_status_published
      expect(PosthogService).to have_received(:track_post_published).once
      expect(ledger).to have_received(:post_published).once
    end

    it "confirms actual visibility and retries only the failed thumbnail" do
      id = "abcdefghijk"
      event.update!(status: :processing, publishing_state: { video_id: id, poll_started: Time.current.iso8601 })
      video = { id: id, snippet: { channelId: "channel" }, status: { uploadStatus: "processed", privacyStatus: "private" } }
      stub_request(:get, "#{api}/videos").with(query: { id: id, part: "status,processingDetails,snippet" })
                                         .to_return(body: { items: [video] }.to_json)
      thumbnail = stub_request(:post, "#{upload}/thumbnails/set").with(query: { videoId: id, uploadType: "media" })
                                                                 .to_return(status: 403).then.to_return(body: '{"items":[{}]}')

      YoutubeProcessingJob.perform_now(event.id)
      expect(event.reload).to be_status_published
      expect(event.publishing_state).to include("actual_visibility" => "private", "thumbnail" => Social::Publishers::Youtube::WARNING)
      Social::Publishers::Youtube.new(event).retry_thumbnail
      expect(event.reload.publishing_state["thumbnail"]).to eq("Applied")
      expect(thumbnail).to have_been_requested.twice
    end
  end

  it "recovers a Bluesky create timeout by DID and stable record key, with byte-indexed link facets" do
    did = "did:plc:#{"a" * 24}"
    pds = "https://demo.us-east.host.bsky.network"
    account = connected_bluesky_account(did, pds)
    event = claimed_event(account, content: "🌱 https://example.com")
    rpc = "#{pds}/xrpc/com.atproto.repo"
    read = stub_request(:get, "#{rpc}.getRecord").with(query: hash_including("repo" => did)).to_return(status: 400,
                                                                                                       body: '{"error":"RecordNotFound"}')
    create = stub_request(:post, "#{rpc}.createRecord").with do |r|
      JSON.parse(r.body).dig("record", "facets", 0, "index") == { "byteStart" => 5, "byteEnd" => 24 }
    end.to_timeout
    described_class.new(event).call
    expect(create).to have_been_requested.once
    key = event.reload.publishing_state.fetch("rkey")
    uri = "at://#{did}/app.bsky.feed.post/#{key}"
    read.to_return(body: { uri: uri, cid: "cid", value: { text: event.content, createdAt: event.publishing_state.fetch("created_at") } }.to_json)
    event.update!(status: :publishing)
    described_class.new(event).call
    expect(event.reload).to have_attributes(status: "published", external_post_id: uri, external_post_url: "https://bsky.app/profile/#{did}/post/#{key}")
    expect(create).to have_been_requested.once
  end

  it "runs every other follow-up when the analytics one fails" do
    account = account_for("linkedin", external_id: "abc")
    stub_request(:post, "https://api.linkedin.com/rest/posts")
      .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:9" })
    allow(PosthogService).to receive(:track_post_published).and_raise(StandardError, "analytics down")
    ledger = instance_double(Points::Ledger, post_published: nil)
    allow(Points::Ledger).to receive(:new).and_return(ledger)
    allow(Rails.error).to receive(:report)
    event = claimed_event(account)

    expect { described_class.new(event).call }
      .to have_enqueued_job(Goals::PublishedJob).with(event.id)
      .and have_enqueued_job(Feed::SyncPostJob).with(event.id)
      .and have_enqueued_job(LinkedinSyncJob).with(workspace.id)
      .and have_enqueued_job(Agents::EventJob).with("post_published", workspace.id, event.user_id)
    expect(event.reload).to be_status_published
    expect(ledger).to have_received(:post_published)
    expect(Rails.error).to have_received(:report)
      .with(an_instance_of(StandardError), hash_including(context: hash_including(follow_up: :analytics)))
  end

  it "checks a Threads container again a minute later instead of holding a worker" do
    account = account_for("threads", external_id: "123")
    account.integration.update!(platform_settings: { user_id: "123" }, token_expires_at: 40.days.from_now)
    api = Threads::OAuthService::API
    container = stub_request(:post, "#{api}/123/threads").to_return(body: { id: "456" }.to_json)
    stub_request(:get, "#{api}/456").with(query: hash_including("fields" => "status"))
                                    .to_return(body: { status: "IN_PROGRESS" }.to_json).then.to_return(body: { status: "FINISHED" }.to_json)
    send_post = stub_request(:post, "#{api}/123/threads_publish").to_return(body: { id: "789" }.to_json)
    stub_request(:get, "#{api}/789").with(query: hash_including("fields" => "permalink"))
                                    .to_return(body: { permalink: "https://www.threads.net/@x/post/1" }.to_json)
    event = claimed_event(account)

    expect { PublishSocialPostJob.perform_now(event.id) }
      .to have_enqueued_job(PublishSocialPostJob).with(event.id).on_queue("publishing")
    expect(event.reload).to have_attributes(status: "publishing", publish_started_at: nil)
    expect(event.publishing_state).to include("container_id" => "456", "ready_checks" => 1)
    PublishSocialPostJob.perform_now(event.id)

    expect(event.reload.status).to eq("published")
    expect([container, send_post]).to all(have_been_requested.once)
  end

  it "publishes to LinkedIn, reading the post id from the header of an empty 201" do
    account = account_for("linkedin", external_id: "abc")
    request = stub_request(:post, "https://api.linkedin.com/rest/posts")
              .with(body: hash_including("author" => "urn:li:person:abc",
                                         "commentary" => "Hello \\(world\\) #launch"),
                    headers: { "Linkedin-Version" => "202611" })
              .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:1" })
    event = claimed_event(account)

    described_class.new(event).call

    expect(request).to have_been_requested
    expect(event.reload).to have_attributes(status: "published", external_post_id: "urn:li:share:1",
                                            linkedin_post_id: "urn:li:share:1", publish_error: nil)
    expect(event.external_post_url).to eq("https://www.linkedin.com/feed/update/urn:li:share:1/")
  end

  it "publishes to a LinkedIn company page as the organization" do
    account = account_for("linkedin", account_type: "organization", external_id: "999")
    request = stub_request(:post, "https://api.linkedin.com/rest/posts")
              .with(body: hash_including("author" => "urn:li:organization:999"))
              .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:2" })

    described_class.new(claimed_event(account)).call

    expect(request).to have_been_requested
  end

  it "uploads an image to LinkedIn and attaches it" do
    account = account_for("linkedin", external_id: "abc")
    stub_request(:post, "https://api.linkedin.com/rest/images?action=initializeUpload")
      .to_return(body: { value: { uploadUrl: "https://upload.linkedin.test/u", image: "urn:li:image:1" } }.to_json)
    upload = stub_request(:put, "https://upload.linkedin.test/u").to_return(status: 201)
    request = stub_request(:post, "https://api.linkedin.com/rest/posts")
              .with(body: hash_including("content" => { "media" => { "id" => "urn:li:image:1" } }))
              .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:3" })

    described_class.new(claimed_event(account, media_asset: image_asset(workspace, user))).call

    expect(upload).to have_been_requested
    expect(request).to have_been_requested
  end

  it "posts a photo to a Facebook Page by link" do
    account = account_for("facebook", account_type: "organization", external_id: "42", access_token: "page-token")
    request = stub_request(:post, "https://graph.facebook.com/v27.0/42/photos")
              .with { |sent| Rack::Utils.parse_query(sent.body)["url"].to_s.include?("/photo.jpeg") }
              .to_return(body: { id: "1", post_id: "42_9" }.to_json)
    event = claimed_event(account, media_asset: image_asset(workspace, user))

    described_class.new(event).call

    expect(request).to have_been_requested
    expect(event.reload.external_post_id).to eq("42_9")
  end

  it "publishes to X with an uploaded image" do
    account = account_for("twitter", handle: "olli")
    stub_request(:post, "https://api.x.com/2/media/upload")
      .with(body: hash_including("media_category" => "tweet_image"))
      .to_return(status: 200, body: { data: { id: "m1" } }.to_json)
    post = stub_request(:post, "https://api.x.com/2/tweets")
           .with(body: hash_including("media" => { "media_ids" => ["m1"] }))
           .to_return(status: 201, body: { data: { id: "55" } }.to_json)
    event = claimed_event(account, media_asset: image_asset(workspace, user))

    described_class.new(event).call

    expect(post).to have_been_requested
    expect(event.reload.external_post_url).to eq("https://x.com/olli/status/55")
  end

  it "publishes to a Facebook Page with the page token" do
    account = account_for("facebook", account_type: "organization", external_id: "42", access_token: "page-token")
    request = stub_request(:post, "https://graph.facebook.com/v27.0/42/feed")
              .with(body: hash_including("access_token" => "page-token"))
              .to_return(status: 200, body: { id: "42_7" }.to_json)
    event = claimed_event(account)

    described_class.new(event).call

    expect(request).to have_been_requested
    expect(event.reload.external_post_id).to eq("42_7")
  end

  it "publishes to Instagram after the media container is ready, reusing the container on the next run" do
    account = account_for("instagram", external_id: "ig1")
    container = stub_request(:post, "https://graph.facebook.com/v27.0/ig1/media").to_return(body: { id: "c1" }.to_json)
    stub_request(:get, %r{graph\.facebook\.com/v27\.0/c1}).to_return(
      { body: { status_code: "IN_PROGRESS" }.to_json }, { body: { status_code: "FINISHED" }.to_json }
    )
    stub_request(:post, "https://graph.facebook.com/v27.0/ig1/media_publish").to_return(body: { id: "p1" }.to_json)
    stub_request(:get, %r{graph\.facebook\.com/v27\.0/p1}).to_return(body: { permalink: "https://instagram.com/p/x" }.to_json)
    event = claimed_event(account, media_asset: image_asset(workspace, user))

    expect { described_class.new(event).call }.to raise_error(Social::Publishers::NotReady)
    expect(event.reload.publishing_state).to include("container_id" => "c1", "ready_checks" => 1)
    described_class.new(event).call

    expect(container).to have_been_requested.once
    expect(event.reload).to have_attributes(status: "published", external_post_url: "https://instagram.com/p/x")
  end

  it "records the network's reason and notifies, without leaking tokens" do
    account = account_for("facebook", account_type: "organization", external_id: "42", access_token: "page-token")
    stub_request(:post, "https://graph.facebook.com/v27.0/42/feed")
      .to_return(status: 400, body: { error: { message: "Session expired" } }.to_json)
    event = claimed_event(account)

    expect { described_class.new(event).call }.to change(Notification, :count).by(1)

    expect(event.reload.status).to eq("failed")
    expect(event.publish_error).to eq("Session expired (HTTP 400)")
  end

  it "does not post to a colleague's personal profile" do
    colleague = member_of(workspace, role: :admin)
    account = create(:social_account, workspace: workspace, user: colleague)
    event = create(:calendar_event, workspace: workspace, user: user, social_account: account,
                                    content: "x", status: :publishing)

    described_class.new(event).call

    expect(event.reload.publish_error).to include("permission")
    expect(a_request(:any, /linkedin/)).not_to have_been_made
  end

  it "does not post through a disconnected account" do
    account = account_for("linkedin")
    event = claimed_event(account)
    account.integration.disconnect!

    described_class.new(event.reload).call

    expect(event.reload.publish_error).to include("disconnected")
  end
end
