# frozen_string_literal: true

require "rails_helper"

# Posts with several images: a carousel on Instagram and Threads, a multi-image
# post on LinkedIn, a multi-photo post on Facebook, and an image set on X and
# Bluesky. Each image keeps its place and its description.
RSpec.describe Social::Publisher, :without_signoff, :x_on_plan do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:images) { Array.new(3) { image_asset(workspace, user) } }
  let(:items) do
    images.each_with_index.map { |image, index| { asset_id: image.id, alt_text: ("Picture #{index + 1}" unless index == 1) }.compact }
  end

  def account_for(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
  end

  def claimed_event(account, **attributes)
    create(:calendar_event, workspace: workspace, user: user, social_account: account, content: "Three pictures",
                            status: :publishing, media_items: items, **attributes)
  end

  def sequence(*ids)
    ids.map { |id| { body: { id: id }.to_json } }
  end

  it "makes an Instagram carousel: one ready container per image, then a CAROUSEL container with the caption" do
    account = account_for("instagram", external_id: "ig1")
    graph = "https://graph.facebook.com/v27.0"
    sent = []
    stub_request(:post, "#{graph}/ig1/media").with { |request| sent << Rack::Utils.parse_query(request.body) }
                                             .to_return(*sequence("c1", "c2", "c3", "parent"))
    stub_request(:get, %r{#{graph}/(c1|c2|c3|parent)\?}).to_return(body: { status_code: "FINISHED" }.to_json)
    publish = stub_request(:post, "#{graph}/ig1/media_publish").with(body: hash_including("creation_id" => "parent"))
                                                               .to_return(body: { id: "p1" }.to_json)
    stub_request(:get, %r{#{graph}/p1\?}).to_return(body: { permalink: "https://instagram.com/p/x" }.to_json)
    event = claimed_event(account)

    described_class.new(event).call

    children = sent.first(3)
    expect(children.pluck("image_url")).to all(include("/photo.jpeg"))
    expect(children.map { |child| [child["is_carousel_item"], child["alt_text"], child.key?("caption")] })
      .to eq([["true", "Picture 1", false], ["true", nil, false], ["true", "Picture 3", false]])
    expect(sent.last).to include("media_type" => "CAROUSEL", "children" => "c1,c2,c3", "caption" => "Three pictures")
    expect(publish).to have_been_requested.once
    expect(event.reload).to have_attributes(status: "published", external_post_url: "https://instagram.com/p/x")
  end

  it "sends one Instagram image with its description" do
    account = account_for("instagram", external_id: "ig1")
    graph = "https://graph.facebook.com/v27.0"
    container = stub_request(:post, "#{graph}/ig1/media")
                .with(body: hash_including("alt_text" => "Picture 1", "caption" => "Three pictures")).to_return(*sequence("c1"))
    stub_request(:get, %r{#{graph}/c1\?}).to_return(body: { status_code: "FINISHED" }.to_json)
    stub_request(:post, "#{graph}/ig1/media_publish").to_return(body: { id: "p1" }.to_json)
    stub_request(:get, %r{#{graph}/p1\?}).to_return(body: { permalink: "https://instagram.com/p/y" }.to_json)

    described_class.new(claimed_event(account, media_items: items.first(1))).call

    expect(container).to have_been_requested.once
  end

  it "posts several photos to a Facebook Page as one post with attached_media" do
    account = account_for("facebook", account_type: "organization", external_id: "42", access_token: "page-token")
    photos = []
    stub_request(:post, "https://graph.facebook.com/v27.0/42/photos").with { |request| photos << Rack::Utils.parse_query(request.body) }
                                                                     .to_return(*sequence("f1", "f2", "f3"))
    feed = stub_request(:post, "https://graph.facebook.com/v27.0/42/feed").with do |request|
      sent = Rack::Utils.parse_query(request.body)
      sent["message"] == "Three pictures" && sent["access_token"] == "page-token" &&
        (0..2).map do |index|
          JSON.parse(sent["attached_media[#{index}]"])
        end == [{ "media_fbid" => "f1" }, { "media_fbid" => "f2" }, { "media_fbid" => "f3" }]
    end.to_return(body: { id: "42_77" }.to_json)
    event = claimed_event(account)

    described_class.new(event).call

    expect(photos).to all(include("published" => "false", "access_token" => "page-token"))
    expect(photos.pluck("alt_text_custom")).to eq(["Picture 1", nil, "Picture 3"])
    expect(feed).to have_been_requested.once
    expect(event.reload).to have_attributes(status: "published", external_post_id: "42_77", external_post_url: "https://www.facebook.com/42_77")
  end

  it "makes a Threads carousel and keeps only the carousel container for a retry" do
    account = account_for("threads", external_id: "123")
    account.integration.update!(platform_settings: { user_id: "123" }, token_expires_at: 40.days.from_now)
    api = Threads::OAuthService::API
    sent = []
    stub_request(:post, "#{api}/123/threads").with { |request| sent << Rack::Utils.parse_query(request.body) }
                                             .to_return(*sequence("t1", "t2", "t3", "parent"))
    stub_request(:get, "#{api}/parent").with(query: hash_including("fields" => "status")).to_return(body: { status: "FINISHED" }.to_json)
    stub_request(:post, "#{api}/123/threads_publish").with(body: hash_including("creation_id" => "parent"))
                                                     .to_return(body: { id: "post1" }.to_json)
    stub_request(:get, "#{api}/post1").with(query: hash_including("fields" => "permalink"))
                                      .to_return(body: { permalink: "https://www.threads.net/@olli/post/1" }.to_json)
    event = claimed_event(account)

    described_class.new(event).call

    expect(sent.first(3)).to all(include("media_type" => "IMAGE", "is_carousel_item" => "true"))
    expect(sent.first(3).pluck("alt_text")).to eq(["Picture 1", nil, "Picture 3"])
    expect(sent.last).to include("media_type" => "CAROUSEL", "children" => "t1,t2,t3", "text" => "Three pictures")
    expect(event.reload).to have_attributes(status: "published", external_post_id: "post1")
    expect(event.publishing_state).to include("container_id" => "parent")
  end

  it "makes a LinkedIn multi-image post with each image's description" do
    account = account_for("linkedin", external_id: "abc")
    stub_request(:post, "https://api.linkedin.com/rest/images?action=initializeUpload").to_return(
      *(1..3).map { |n| { body: { value: { uploadUrl: "https://upload.linkedin.test/#{n}", image: "urn:li:image:#{n}" } }.to_json } }
    )
    uploads = (1..3).map { |n| stub_request(:put, "https://upload.linkedin.test/#{n}").to_return(status: 201) }
    post = stub_request(:post, "https://api.linkedin.com/rest/posts")
           .with(body: hash_including("content" => { "multiImage" => { "images" => [
                                        { "id" => "urn:li:image:1", "altText" => "Picture 1" },
                                        { "id" => "urn:li:image:2" },
                                        { "id" => "urn:li:image:3", "altText" => "Picture 3" }
                                      ] } }))
           .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:9" })

    described_class.new(claimed_event(account)).call

    expect(uploads).to all(have_been_requested.once)
    expect(post).to have_been_requested.once
  end

  it "describes a single LinkedIn image" do
    account = account_for("linkedin", external_id: "abc")
    stub_request(:post, "https://api.linkedin.com/rest/images?action=initializeUpload")
      .to_return(body: { value: { uploadUrl: "https://upload.linkedin.test/u", image: "urn:li:image:1" } }.to_json)
    stub_request(:put, "https://upload.linkedin.test/u").to_return(status: 201)
    post = stub_request(:post, "https://api.linkedin.com/rest/posts")
           .with(body: hash_including("content" => { "media" => { "id" => "urn:li:image:1", "altText" => "Picture 1" } }))
           .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:10" })

    described_class.new(claimed_event(account, media_items: items.first(1))).call

    expect(post).to have_been_requested.once
  end

  it "attaches several images to an X post in order, describing those that have descriptions" do
    account = account_for("twitter", handle: "olli")
    stub_request(:post, "https://api.x.com/2/media/upload").to_return(*(1..3).map { |n| { body: { data: { id: "m#{n}" } }.to_json } })
    described = []
    stub_request(:post, "https://api.x.com/2/media/metadata").with { |request| described << JSON.parse(request.body) }.to_return(body: "{}")
    post = stub_request(:post, "https://api.x.com/2/tweets")
           .with(body: hash_including("media" => { "media_ids" => %w[m1 m2 m3] }))
           .to_return(status: 201, body: { data: { id: "55" } }.to_json)
    event = claimed_event(account)

    described_class.new(event).call

    expect(described).to eq([{ "id" => "m1", "metadata" => { "alt_text" => { "text" => "Picture 1" } } },
                             { "id" => "m3", "metadata" => { "alt_text" => { "text" => "Picture 3" } } }])
    expect(post).to have_been_requested.once
    expect(event.reload.external_post_url).to eq("https://x.com/olli/status/55")
  end

  # Stubs a Bluesky account's server. Returns what createRecord received, once it has.
  def stub_bluesky(account, did)
    pds = "https://demo.us-east.host.bsky.network"
    account.integration.update!(platform_settings: { did: did }, refresh_token: [Bluesky::OAuthService.new.private_pem, "refresh"].to_json,
                                token_expires_at: 1.day.from_now)
    allow(Bluesky::OAuthService).to receive(:discover).with(did).and_return([pds, "olli.bsky.social"])
    rpc = "#{pds}/xrpc/com.atproto.repo"
    stub_request(:get, "#{rpc}.getRecord").with(query: hash_including("repo" => did)).to_return(status: 400, body: '{"error":"RecordNotFound"}')
    blobs = (1..3).map { |n| { "$type" => "blob", "ref" => { "$link" => "cid#{n}" }, "mimeType" => "image/jpeg", "size" => 9 } }
    stub_request(:post, "#{rpc}.uploadBlob").to_return(*blobs.map { |blob| { body: { blob: blob }.to_json } })
    record = {}
    stub_request(:post, "#{rpc}.createRecord").to_return do |request|
      record.replace(JSON.parse(request.body))
      { body: { uri: "at://#{did}/app.bsky.feed.post/#{record["rkey"]}", cid: "cid" }.to_json }
    end
    record
  end

  it "embeds several images in a Bluesky post with their descriptions and shapes" do
    did = "did:plc:#{"b" * 24}"
    account = account_for("bluesky", external_id: did)
    record = stub_bluesky(account, did)
    images.first.file.blob.update!(metadata: { "width" => 1200, "height" => 900, "analyzed" => true })
    event = claimed_event(account)

    described_class.new(event).call

    expect(event.reload).to be_status_published
    embed = record.dig("record", "embed")
    expect(embed["$type"]).to eq("app.bsky.embed.images")
    expect(embed["images"].pluck("alt")).to eq(["Picture 1", "", "Picture 3"])
    expect(embed["images"].map { |image| image.dig("image", "ref", "$link") }).to eq(%w[cid1 cid2 cid3])
    expect(embed["images"].pluck("aspectRatio")).to eq([{ "width" => 1200, "height" => 900 }, nil, nil])
  end

  describe "the per-network limits" do
    def problems(platform, assets)
      Social::PostRules.errors(platform, "Words", assets)
    end

    it "refuses more images than the network takes, naming the limit" do
      five = Array.new(5) { image_asset(workspace, user) }
      expect(problems("bluesky", five)).to include("Bluesky takes up to 4 images in one post; this post has 5.")
      expect(problems("twitter", five)).to be_empty
      eleven = Array.new(11) { image_asset(workspace, user) }
      expect(problems("facebook", eleven)).to include("Facebook takes up to 10 images in one post; this post has 11.")
      expect(problems("linkedin", eleven)).to be_empty
    end

    it "keeps a video alone, and YouTube to one video" do
      mixed = [image_asset(workspace, user), video_asset(workspace, user)]
      expect(problems("linkedin", mixed)).to include("A video goes alone. Post several images, or one video.")
      expect(problems("youtube", mixed)).to eq(["YouTube takes one video, not several files."])
    end

    it "names the image a format problem belongs to" do
      list = [image_asset(workspace, user), image_asset(workspace, user, content_type: "image/png")]
      expect(problems("instagram", list)).to include("Image 2: Instagram accepts JPEG images only.")
    end

    it "refuses the post when it is scheduled, not hours later" do
      account = account_for("bluesky", external_id: "did:plc:#{"c" * 24}")
      event = build(:calendar_event, workspace: workspace, user: user, social_account: account, content: "Too many",
                                     media_items: Array.new(5) { { asset_id: image_asset(workspace, user).id } })

      expect(event).not_to be_valid
      expect(event.errors.full_messages).to include("Bluesky takes up to 4 images in one post; this post has 5.")
    end
  end
end
