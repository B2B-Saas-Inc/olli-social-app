# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::Publisher do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }

  def claimed_event(account, **attributes)
    create(:calendar_event, workspace: workspace, user: user, social_account: account,
                            content: "Hello (world) #launch", status: :publishing, **attributes)
  end

  def account_for(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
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

  it "publishes to Instagram after the media container is ready" do
    account = account_for("instagram", external_id: "ig1")
    stub_request(:post, "https://graph.instagram.com/v27.0/ig1/media").to_return(body: { id: "c1" }.to_json)
    stub_request(:get, %r{graph\.instagram\.com/v27\.0/c1}).to_return(
      { body: { status_code: "IN_PROGRESS" }.to_json }, { body: { status_code: "FINISHED" }.to_json }
    )
    stub_request(:post, "https://graph.instagram.com/v27.0/ig1/media_publish").to_return(body: { id: "p1" }.to_json)
    stub_request(:get, %r{graph\.instagram\.com/v27\.0/p1}).to_return(body: { permalink: "https://instagram.com/p/x" }.to_json)
    stub_const("Social::Publishers::Instagram::POLL_SECONDS", 0)
    event = claimed_event(account, media_asset: image_asset(workspace, user))

    described_class.new(event).call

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
