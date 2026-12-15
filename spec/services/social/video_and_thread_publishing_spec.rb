# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::Publisher, :without_signoff, :x_on_plan do # rubocop:disable RSpec/SpecFilePathFormat
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:publisher_sleeps) { [] }

  def account_for(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
  end

  def claimed_event(account, **attributes)
    create(:calendar_event, workspace: workspace, user: user, social_account: account,
                            content: "First", status: :publishing, **attributes)
  end

  def publish(event)
    Social::Publisher.new(event).call
    event.reload
  end

  def tweet_stub(text, id, reply_to: nil)
    body = { "text" => text }
    body["reply"] = { "in_reply_to_tweet_id" => reply_to } if reply_to
    stub_request(:post, "https://api.x.com/2/tweets")
      .with(body: body)
      .to_return(status: 201, body: { data: { id: id } }.to_json)
  end

  describe "an X thread" do
    let(:account) { account_for("twitter", handle: "olli") }

    it "posts each reply under the one before it" do
      posts = [tweet_stub("First", "1"), tweet_stub("Second", "2", reply_to: "1"), tweet_stub("Third", "3", reply_to: "2")]

      event = publish(claimed_event(account, thread_replies: %w[Second Third]))

      expect(posts).to all(have_been_requested.once)
      expect(event).to have_attributes(status: "published", external_post_id: "1", thread_post_ids: %w[1 2 3],
                                       external_post_url: "https://x.com/olli/status/1")
    end

    it "shows the Free plan's Olli line in its preview exactly where it is sent: on the first post only" do
      allow(Social::Signoff).to receive(:required?).and_return(true)
      first = "First\n\nPosted via Olli Social"
      posts = [tweet_stub(first, "1"), tweet_stub("Second", "2", reply_to: "1")]
      event = claimed_event(account, thread_replies: %w[Second])
      preview = PostPreviews::Presenter.new(event).as_json

      publish(event)

      expect(posts).to all(have_been_requested.once)
      expect(preview.values_at(:content, :thread_replies)).to eq([first, ["Second"]])
    end

    it "keeps what X accepted when a reply fails, and a retry sends only the rest" do
      first = tweet_stub("First", "1")
      stub_request(:post, "https://api.x.com/2/tweets")
        .with(body: hash_including("text" => "Second"))
        .to_return({ status: 403, body: { detail: "Reply refused." }.to_json },
                   { status: 201, body: { data: { id: "2" } }.to_json })

      event = publish(claimed_event(account, thread_replies: ["Second"]))

      expect(event).to have_attributes(status: "failed", thread_post_ids: ["1"],
                                       external_post_url: "https://x.com/olli/status/1")
      expect(event.publish_error).to include("accepted 1 of 2", "Reply refused.", "Retry sends only the rest")

      event.update_columns(status: CalendarEvent.statuses[:publishing])
      event = publish(event)

      expect(first).to have_been_requested.once
      expect(event).to have_attributes(status: "published", thread_post_ids: %w[1 2])
    end

    it "lets only the unsent replies of a partly posted thread change" do
      event = claimed_event(account, thread_replies: %w[Second Third])
      event.update_columns(status: CalendarEvent.statuses[:failed], thread_post_ids: %w[1 2])

      expect(event.update(thread_replies: ["Second", "Third, corrected"])).to be(true)
      expect(event.update(thread_replies: %w[Changed Third])).to be(false)
      expect(event.reload.update(content: "Changed")).to be(false)
      expect(event.errors.full_messages.join).to include("already on X")
    end
  end

  it "uploads a video to X in segments and waits for it" do
    account = account_for("twitter", handle: "olli")
    allow_any_instance_of(Social::Publishers::Twitter).to receive(:sleep) # rubocop:disable RSpec/AnyInstance
    started = stub_request(:post, "https://api.x.com/2/media/upload/initialize")
              .with(body: hash_including("media_category" => "tweet_video", "total_bytes" => 3.megabytes))
              .to_return(body: { data: { id: "m1" } }.to_json)
    segments = stub_request(:post, "https://api.x.com/2/media/upload/m1/append").to_return(body: { data: {} }.to_json)
    stub_request(:post, "https://api.x.com/2/media/upload/m1/finalize")
      .to_return(body: { data: { processing_info: { state: "pending", check_after_secs: 1 } } }.to_json)
    status = stub_request(:get, "https://api.x.com/2/media/upload?command=STATUS&media_id=m1")
             .to_return(body: { data: { processing_info: { state: "succeeded" } } }.to_json)
    post = stub_request(:post, "https://api.x.com/2/tweets")
           .with(body: hash_including("media" => { "media_ids" => ["m1"] }))
           .to_return(status: 201, body: { data: { id: "9" } }.to_json)

    event = publish(claimed_event(account, media_asset: video_asset(workspace, user, bytes: 3.megabytes)))

    expect([started, status, post]).to all(have_been_requested)
    expect(segments).to have_been_requested.twice
    expect(event.status).to eq("published")
  end

  it "uploads a video to LinkedIn in the parts it asks for and attaches it" do # rubocop:disable RSpec/ExampleLength
    account = account_for("linkedin", external_id: "abc")
    size = 100.kilobytes
    stub_request(:post, "https://api.linkedin.com/rest/videos?action=initializeUpload")
      .with(body: hash_including("initializeUploadRequest" => hash_including("fileSizeBytes" => size)))
      .to_return(body: { value: { video: "urn:li:video:1", uploadToken: "",
                                  uploadInstructions: [
                                    { uploadUrl: "https://upload.linkedin.test/1", firstByte: 0, lastByte: 999 },
                                    { uploadUrl: "https://upload.linkedin.test/2", firstByte: 1000, lastByte: size - 1 }
                                  ] } }.to_json)
    first = stub_request(:put, "https://upload.linkedin.test/1")
            .with { |sent| sent.body.bytesize == 1000 }.to_return(status: 200, headers: { "etag" => "e1" })
    second = stub_request(:put, "https://upload.linkedin.test/2")
             .with { |sent| sent.body.bytesize == size - 1000 }.to_return(status: 200, headers: { "etag" => "e2" })
    finish = stub_request(:post, "https://api.linkedin.com/rest/videos?action=finalizeUpload")
             .with(body: hash_including("finalizeUploadRequest" => hash_including("uploadedPartIds" => %w[e1 e2])))
             .to_return(status: 200, body: "")
    stub_request(:get, "https://api.linkedin.com/rest/videos/urn%3Ali%3Avideo%3A1")
      .to_return(body: { status: "AVAILABLE" }.to_json)
    post = stub_request(:post, "https://api.linkedin.com/rest/posts")
           .with(body: hash_including("content" => { "media" => { "id" => "urn:li:video:1", "title" => "clip" } }))
           .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:7" })

    event = publish(claimed_event(account, media_asset: video_asset(workspace, user, bytes: size)))

    expect([first, second, finish, post]).to all(have_been_requested)
    expect(event.status).to eq("published")
  end

  it "publishes a video to a Facebook Page through the video host" do
    account = account_for("facebook", account_type: "organization", external_id: "42", access_token: "page-token")
    request = stub_request(:post, "https://graph-video.facebook.com/v27.0/42/videos")
              .with { |sent| Rack::Utils.parse_query(sent.body)["file_url"].to_s.include?("/clip.mp4") }
              .to_return(body: { id: "77" }.to_json)

    event = publish(claimed_event(account, media_asset: video_asset(workspace, user)))

    expect(request).to have_been_requested
    expect(event).to have_attributes(status: "published", external_post_url: "https://www.facebook.com/42/videos/77")
  end

  it "publishes a video to Instagram as a reel once it is processed, checking again later instead of sleeping" do
    account = account_for("instagram", external_id: "17")
    allow(Instagram::ConnectionToken).to receive(:call).and_return("token")
    graph = Instagram::OAuthService.graph_url
    container = stub_request(:post, "#{graph}/17/media")
                .with { |sent| Rack::Utils.parse_query(sent.body).values_at("media_type", "caption") == %w[REELS First] }
                .to_return(body: { id: "c1" }.to_json)
    stub_request(:get, "#{graph}/c1").with(query: hash_including("fields" => "status_code"))
                                     .to_return({ body: { status_code: "IN_PROGRESS" }.to_json },
                                                { body: { status_code: "FINISHED" }.to_json })
    stub_request(:post, "#{graph}/17/media_publish").to_return(body: { id: "p1" }.to_json)
    stub_request(:get, "#{graph}/p1").with(query: hash_including("fields" => "permalink"))
                                     .to_return(body: { permalink: "https://www.instagram.com/reel/x/" }.to_json)

    event = claimed_event(account, media_asset: video_asset(workspace, user))

    expect { PublishSocialPostJob.perform_now(event.id) }
      .to have_enqueued_job(PublishSocialPostJob).with(event.id).on_queue("publishing")
    expect(event.reload).to have_attributes(status: "publishing", publish_started_at: nil)
    PublishSocialPostJob.perform_now(event.id)

    expect(container).to have_been_requested.once
    expect(event.reload.status).to eq("published")
  end

  describe "rules" do
    it "checks videos per network" do
      quicktime = video_asset(workspace, user, content_type: "video/quicktime")
      tiny = video_asset(workspace, user, bytes: 10)

      expect(Social::PostRules.errors("linkedin", "a", quicktime)).to include("LinkedIn accepts MP4 videos only.")
      expect(Social::PostRules.errors("linkedin", "a", tiny)).to include("LinkedIn videos must be at least 75 KB.")
      expect(Social::PostRules.errors("instagram", "a", quicktime)).to be_empty
    end

    it "checks thread replies" do
      expect(Social::PostRules.errors("linkedin", "a", nil, replies: ["b"])).to include("LinkedIn does not support reply threads.")
      expect(Social::PostRules.errors("twitter", "a", nil, replies: ["", "b" * 281]))
        .to include("X reply 1 is empty.", "X reply 2 allows 280 characters; it has 281.")
      expect(Social::PostRules.errors("twitter", "a", nil, replies: ["b"] * 25).join).to include("at most 24")
    end

    it "limits Instagram hashtags" do
      expect(Social::PostRules.errors("instagram", "#a " * 31, image_asset(workspace, user)).join).to include("30 hashtags")
    end
  end
end
