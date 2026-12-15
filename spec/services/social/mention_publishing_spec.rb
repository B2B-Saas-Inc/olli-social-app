# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Publishing posts with tags", :without_signoff, :x_on_plan do # rubocop:disable RSpec/DescribeClass
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:jane) do
    create(:mention_profile, workspace: workspace, name: "Jane Smith", linkedin_urn: "urn:li:person:abc123",
                             twitter_handle: "janes", bluesky_handle: "jane.bsky.social", bluesky_did: "did:plc:jane")
  end
  let(:tag) { "@[Jane Smith](mention:#{jane.id})" }

  def account_for(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
  end

  def claimed_event(account, **attributes)
    create(:calendar_event, workspace: workspace, user: user, social_account: account, status: :publishing, **attributes)
  end

  it "tags on LinkedIn with the person's URN" do
    request = stub_request(:post, "https://api.linkedin.com/rest/posts")
              .with(body: hash_including("commentary" => "Thanks @[Jane Smith](urn:li:person:abc123) \\(and team\\)"))
              .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:9" })

    Social::Publisher.new(claimed_event(account_for("linkedin", external_id: "me"), content: "Thanks #{tag} (and team)")).call

    expect(request).to have_been_requested
  end

  it "tags on X with the handle, in the first post and in replies" do
    posts = []
    stub_request(:post, "https://api.x.com/2/tweets").to_return do |sent|
      posts << JSON.parse(sent.body)["text"]
      { status: 201, body: { data: { id: posts.size.to_s } }.to_json }
    end

    event = claimed_event(account_for("twitter", handle: "olli"), content: "Hi #{tag}", thread_replies: ["More from #{tag}"])
    Social::Publisher.new(event).call

    expect(posts).to eq(["Hi @janes", "More from @janes"])
  end

  def bluesky_account(did, pds)
    account = account_for("bluesky", external_id: did)
    account.integration.update!(platform_settings: { did: did }, refresh_token: [Bluesky::OAuthService.new.private_pem, "refresh"].to_json,
                                token_expires_at: 1.day.from_now)
    allow(Bluesky::OAuthService).to receive(:discover).with(did).and_return([pds, "me.bsky.social"])
    account
  end

  it "tags on Bluesky with a mention facet next to the link facets" do
    did = "did:plc:#{"a" * 24}"
    pds = "https://demo.us-east.host.bsky.network"
    account = bluesky_account(did, pds)
    rpc = "#{pds}/xrpc/com.atproto.repo"
    missing = { status: 400, body: '{"error":"RecordNotFound"}' }
    stub_request(:get, "#{rpc}.getRecord").with(query: hash_including("repo" => did)).to_return(missing)
    sent = nil
    stub_request(:post, "#{rpc}.createRecord").to_return do |request|
      sent = JSON.parse(request.body)
      { body: { uri: "at://#{did}/app.bsky.feed.post/#{sent["rkey"]}", cid: "cid" }.to_json }
    end

    Social::Publisher.new(claimed_event(account, content: "https://example.com #{tag}")).call

    record = sent.fetch("record")
    expect(record["text"]).to eq("https://example.com @jane.bsky.social")
    expect(record["facets"].map { |facet| facet.dig("features", 0, "$type") })
      .to eq(%w[app.bsky.richtext.facet#link app.bsky.richtext.facet#mention])
    expect(record["facets"].last).to include("index" => { "byteStart" => 20, "byteEnd" => 37 },
                                             "features" => [{ "$type" => "app.bsky.richtext.facet#mention", "did" => "did:plc:jane" }])
  end

  it "writes the name on Facebook, which has no tags for people" do
    request = stub_request(:post, "https://graph.facebook.com/v27.0/42/feed")
              .with(body: hash_including("message" => "Hi Jane Smith"))
              .to_return(body: { id: "42_1" }.to_json)
    account = account_for("facebook", account_type: "organization", external_id: "42", access_token: "page-token")

    Social::Publisher.new(claimed_event(account, content: "Hi #{tag}")).call

    expect(request).to have_been_requested
  end
end
