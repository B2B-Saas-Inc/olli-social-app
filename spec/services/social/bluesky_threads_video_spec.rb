# frozen_string_literal: true

require "rails_helper"

# One video to Bluesky and Threads. Every call to either network is stubbed:
# nothing here has been tried against the real services.
RSpec.describe Social::Publisher, :without_signoff, :x_on_plan do # rubocop:disable RSpec/SpecFilePathFormat
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:video) { video_asset(workspace, user) }

  def account_for(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
  end

  def claimed_event(account, **attributes)
    create(:calendar_event, workspace: workspace, user: user, social_account: account,
                            content: "Watch this", status: :publishing, media_asset: video, **attributes)
  end

  def problems(platform, asset)
    Social::PostRules.errors(platform, "Words", asset)
  end

  def expect_unrequested(*stubs)
    stubs.each { |stub| expect(stub).not_to have_been_requested }
  end

  def with_size(asset, bytes)
    asset.file.blob.update_column(:byte_size, bytes)
    asset
  end

  describe "what each network accepts" do
    it "takes one MP4 on both networks, and MOV on Threads" do
      expect(problems("bluesky", video)).to be_empty
      expect(problems("threads", video)).to be_empty
      expect(problems("threads", video_asset(workspace, user, content_type: "video/quicktime"))).to be_empty
    end

    it "refuses a format the network does not take, naming the formats" do
      mov = video_asset(workspace, user, content_type: "video/quicktime")
      webm = video_asset(workspace, user, content_type: "video/webm")

      expect(problems("bluesky", mov)).to eq(["Bluesky accepts MP4 videos only."])
      expect(problems("threads", webm)).to eq(["Threads accepts MP4, MOV videos only."])
    end

    it "refuses a video over the network's size, naming it" do
      expect(problems("bluesky", with_size(video_asset(workspace, user), 300.megabytes))).to be_empty
      expect(problems("bluesky", with_size(video_asset(workspace, user), 300.megabytes + 1))).to eq(["Bluesky videos must be under 300 MB."])
      expect(problems("threads", with_size(video_asset(workspace, user), 500.megabytes + 1))).to eq(["Threads videos must be under 500 MB."])
    end

    it "refuses a video mixed with images, and an image-only network's picture rules still hold" do
      mixed = [video, image_asset(workspace, user)]

      expect(problems("bluesky", mixed)).to include("A video goes alone. Post several images, or one video.")
      expect(problems("threads", mixed)).to include("A video goes alone. Post several images, or one video.")
    end

    it "accepts the one MP4 for all seven accounts, so the post is not refused as a whole" do
      %w[linkedin twitter facebook instagram threads bluesky youtube].each do |platform|
        expect(problems(platform, video)).to be_empty
      end
    end

    it "refuses the Bluesky post at scheduling, not hours later" do
      account = account_for("bluesky", external_id: "did:plc:#{"c" * 24}")
      event = build(:calendar_event, workspace: workspace, user: user, social_account: account, content: "Big",
                                     media_asset: with_size(video_asset(workspace, user), 301.megabytes))

      expect(event).not_to be_valid
      expect(event.errors.full_messages).to include("Bluesky videos must be under 300 MB.")
    end
  end

  describe "Threads" do
    let(:account) { account_for("threads", external_id: "123") }
    let(:api) { Threads::OAuthService::API }
    let(:event) { claimed_event(account) }

    before { account.integration.update!(platform_settings: { user_id: "123" }, token_expires_at: 40.days.from_now) }

    def container_stub
      stub_request(:post, "#{api}/123/threads").with do |request|
        sent = Rack::Utils.parse_query(request.body)
        sent["media_type"] == "VIDEO" && sent["text"] == "Watch this" &&
          sent["video_url"].to_s.start_with?("http") && !sent.key?("image_url")
      end.to_return(body: { id: "456" }.to_json)
    end

    def status_stub(*answers)
      stub_request(:get, "#{api}/456").with(query: hash_including("fields" => "status,error_message"))
                                      .to_return(*answers.map { |answer| { body: answer.to_json } })
    end

    def publish_stubs
      send_post = stub_request(:post, "#{api}/123/threads_publish").with(body: hash_including("creation_id" => "456"))
                                                                   .to_return(body: { id: "789" }.to_json)
      stub_request(:get, "#{api}/789").with(query: hash_including("fields" => "permalink"))
                                      .to_return(body: { permalink: "https://www.threads.com/@olli/post/1" }.to_json)
      send_post
    end

    it "makes a video container from a public link, waits until it is FINISHED, then publishes it" do
      container = container_stub
      status_stub({ status: "IN_PROGRESS" }, { status: "FINISHED" })
      send_post = publish_stubs

      expect { PublishSocialPostJob.perform_now(event.id) }
        .to have_enqueued_job(PublishSocialPostJob).with(event.id).on_queue("publishing")
      expect(event.reload).to have_attributes(status: "publishing")
      expect(send_post).not_to have_been_requested
      PublishSocialPostJob.perform_now(event.id)

      expect([container, send_post]).to all(have_been_requested.once)
      expect(event.reload).to have_attributes(status: "published", external_post_id: "789",
                                              external_post_url: "https://www.threads.com/@olli/post/1")
    end

    it "fails with a plain message, and never publishes, when Threads rejects the video" do
      container_stub
      status_stub({ status: "ERROR", error_message: "INVALID_DURATION" })
      send_post = publish_stubs

      described_class.new(event).call

      expect(send_post).not_to have_been_requested
      expect(event.reload).to have_attributes(status: "failed", publish_error: "Threads videos run up to 5 minutes.")
    end

    it "gives up with a message after six checks of a container that stays IN_PROGRESS" do
      container_stub
      status = status_stub({ status: "IN_PROGRESS" })
      send_post = publish_stubs

      5.times { expect { described_class.new(event.reload).call }.to raise_error(Social::Publishers::NotReady) }
      described_class.new(event.reload).call

      expect(status).to have_been_requested.times(6)
      expect(send_post).not_to have_been_requested
      expect(event.reload).to have_attributes(status: "failed", publish_error: "Threads is still preparing this video. Retry later.")
    end

    it "never sends a post that is already published again" do
      container = container_stub
      send_post = publish_stubs
      event.update!(publishing_state: { "container_id" => "456", "post_id" => "789" })

      described_class.new(event).call

      expect_unrequested(container, send_post)
      expect(event.reload).to have_attributes(status: "published", external_post_id: "789")
    end

    it "does not send another copy when the publish answer was lost" do
      container = container_stub
      stub_request(:get, "#{api}/456").with(query: hash_including("fields" => /\Astatus/))
                                      .to_return({ body: { status: "FINISHED" }.to_json }, { body: { status: "PUBLISHED" }.to_json })
      send_post = stub_request(:post, "#{api}/123/threads_publish").to_timeout

      described_class.new(event).call
      event.reload.update!(status: :publishing)
      described_class.new(event).call

      expect([container, send_post]).to all(have_been_requested.once)
      expect(event.reload.publish_error).to include("Check the profile")
    end
  end

  describe "Bluesky" do
    let(:did) { "did:plc:#{"a" * 24}" }
    let(:pds) { "https://demo.us-east.host.bsky.network" }
    let(:rpc) { "#{pds}/xrpc/com.atproto.repo" }
    let(:service) { "https://video.bsky.app/xrpc" }
    let(:blob) { { "$type" => "blob", "ref" => { "$link" => "bafkreivideo" }, "mimeType" => "video/mp4", "size" => 102_400 } }
    let(:account) { account_for("bluesky", external_id: did) }
    let(:event) { claimed_event(account) }
    let(:records) { [] }

    before do
      account.integration.update!(platform_settings: { did: did }, refresh_token: [Bluesky::OAuthService.new.private_pem, "refresh"].to_json,
                                  token_expires_at: 1.day.from_now, scopes: Bluesky::OAuthService::SCOPE.split)
      allow(Bluesky::OAuthService).to receive(:discover).with(did).and_return([pds, "olli.bsky.social"])
      stub_request(:get, "#{rpc}.getRecord").with(query: hash_including("repo" => did))
                                            .to_return(status: 400, body: '{"error":"RecordNotFound"}')
    end

    def service_token_stub
      stub_request(:get, "#{pds}/xrpc/com.atproto.server.getServiceAuth")
        .with(query: hash_including("aud" => "did:web:demo.us-east.host.bsky.network", "lxm" => "com.atproto.repo.uploadBlob"))
        .to_return(body: { token: "service-token" }.to_json)
    end

    def upload_stub(**answer)
      stub_request(:post, "#{service}/app.bsky.video.uploadVideo")
        .with(query: { did: did, name: "video.mp4" },
              headers: { "Authorization" => "Bearer service-token", "Content-Type" => "video/mp4" }) { |sent| sent.body.bytesize == 100.kilobytes }
        .to_return({ body: { jobId: "job1", did: did, state: "JOB_STATE_CREATED" }.to_json }.merge(answer))
    end

    def job_stub(*answers)
      stub_request(:get, "#{service}/app.bsky.video.getJobStatus").with(query: { jobId: "job1" })
                                                                  .to_return(*answers.map { |answer| { body: { jobStatus: answer }.to_json } })
    end

    def create_stub
      stub_request(:post, "#{rpc}.createRecord").to_return do |request|
        sent = JSON.parse(request.body)
        records << sent
        { body: { uri: "at://#{did}/app.bsky.feed.post/#{sent["rkey"]}", cid: "cid" }.to_json }
      end
    end

    def created_record(_stub)
      records.last.fetch("record")
    end

    it "uploads the video, waits for Bluesky to process it, then posts it as a video embed" do # rubocop:disable RSpec/MultipleExpectations
      token = service_token_stub
      upload = upload_stub
      job_stub({ "jobId" => "job1", "state" => "JOB_STATE_ENCODING", "progress" => 40 },
               { "jobId" => "job1", "state" => "JOB_STATE_COMPLETED", "blob" => blob })
      create = create_stub

      expect { described_class.new(event).call }.to raise_error(Social::Publishers::NotReady)
      expect(create).not_to have_been_requested
      expect(event.reload.publishing_state).to include("video_job_id" => "job1")
      described_class.new(event).call

      expect([token, upload, create]).to all(have_been_requested.once)
      record = created_record(create)
      expect(record["embed"]).to eq("$type" => "app.bsky.embed.video", "video" => blob)
      expect(record["text"]).to eq("Watch this")
      expect(event.reload).to have_attributes(status: "published", external_post_id: start_with("at://#{did}/app.bsky.feed.post/"))
    end

    it "sends the video's shape" do
      video.file.blob.update!(metadata: video.file.blob.metadata.merge("width" => 1080, "height" => 1920))
      event = claimed_event(account)
      service_token_stub
      upload_stub
      job_stub({ "jobId" => "job1", "state" => "JOB_STATE_COMPLETED", "blob" => blob })
      create = create_stub

      described_class.new(event).call

      expect(created_record(create)["embed"]).to include("aspectRatio" => { "width" => 1080, "height" => 1920 })
    end

    it "fails with a plain message, and posts nothing, when Bluesky's job fails" do
      service_token_stub
      upload_stub
      job_stub({ "jobId" => "job1", "state" => "JOB_STATE_FAILED", "failureCode" => "validation_failure", "error" => "raw detail" })
      create = create_stub

      described_class.new(event).call

      expect(create).not_to have_been_requested
      expect(event.reload).to have_attributes(status: "failed",
                                              publish_error: "Bluesky does not accept this video. Check its length, size and format.")
    end

    it "gives up with a message after thirty checks of a job that never finishes" do
      service_token_stub
      upload = upload_stub
      status = job_stub({ "jobId" => "job1", "state" => "JOB_STATE_ENCODING" })
      create = create_stub

      29.times { expect { described_class.new(event.reload).call }.to raise_error(Social::Publishers::NotReady) }
      described_class.new(event.reload).call

      expect(upload).to have_been_requested.once
      expect(status).to have_been_requested.times(30)
      expect(create).not_to have_been_requested
      expect(event.reload).to have_attributes(status: "failed", publish_error: "Bluesky was still processing the video. Retry in a few minutes.")
    end

    it "follows the earlier job when Bluesky already holds the same video" do
      service_token_stub
      upload = upload_stub(status: 409, body: { jobId: "job1", error: "already_exists", state: "JOB_STATE_COMPLETED" }.to_json)
      stub_request(:get, "#{service}/app.bsky.video.getJobStatus").with(query: { jobId: "job1" })
                                                                  .to_return(status: 409, body: { jobStatus: { jobId: "job1", error: "already_exists",
                                                                                                               blob: blob } }.to_json)
      create = create_stub

      described_class.new(event).call

      expect([upload, create]).to all(have_been_requested.once)
      expect(event.reload).to be_status_published
    end

    it "does not show Bluesky's own error text, only a fixed message, when the upload is refused" do
      service_token_stub
      upload_stub(status: 400, body: { error: "secret detail https://x.test/?token=abc" }.to_json)

      described_class.new(event).call

      expect(event.reload).to have_attributes(status: "failed", publish_error: "Bluesky could not take the video. Try again.")
    end

    it "asks an account connected before video support to reconnect, and uploads nothing" do
      account.integration.update!(scopes: Bluesky::OAuthService::BASE_SCOPE.split)
      token = service_token_stub
      create = create_stub

      described_class.new(event).call

      expect_unrequested(token, create)
      expect(event.reload).to have_attributes(status: "failed", publish_error: "Reconnect this Bluesky account to post video.")
    end

    it "does not upload the video again once it has been processed" do
      token = service_token_stub
      upload = upload_stub
      event.update!(publishing_state: { "rkey" => "3kabcdefghijk", "created_at" => Time.current.iso8601(6), "video_blob" => blob })
      create = create_stub

      described_class.new(event).call

      expect_unrequested(token, upload)
      expect(create).to have_been_requested.once
      expect(event.reload).to be_status_published
    end

    it "never sends a post that is already on Bluesky again" do
      created_at = Time.current.iso8601(6)
      event.update!(publishing_state: { "rkey" => "3kabcdefghijk", "created_at" => created_at })
      uri = "at://#{did}/app.bsky.feed.post/3kabcdefghijk"
      stub_request(:get, "#{rpc}.getRecord").with(query: hash_including("repo" => did))
                                            .to_return(body: { uri: uri, cid: "cid", value: { text: "Watch this", createdAt: created_at } }.to_json)
      token = service_token_stub
      upload = upload_stub
      create = create_stub

      described_class.new(event).call

      expect_unrequested(token, upload, create)
      expect(event.reload).to have_attributes(status: "published", external_post_id: uri)
    end
  end
end
