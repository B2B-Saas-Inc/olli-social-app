# frozen_string_literal: true

require "rails_helper"

# A member's one-click action: sent once through their own account, kept with
# the network's id as proof, and credited only when the network confirms it.
RSpec.describe DeliverAmplificationActionJob do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:submitter) { member_of(workspace) }
  let(:me) { member_of(workspace) }
  let(:post) do
    AmplificationPost.create!(workspace: workspace, submitted_by: submitter, platform: "linkedin", original_post_id: "7000",
                              post_url: "https://www.linkedin.com/feed/update/urn:li:activity:7000/")
  end
  let!(:my_account) do
    create(:social_account, workspace: workspace, user: me, platform_name: "linkedin", external_id: "me1").tap do |account|
      account.integration.update!(scopes: %w[w_member_social w_member_social_feed])
    end
  end
  let(:reshare_url) { "https://api.linkedin.com/rest/posts" }

  def request_action(kind = "repost", body: nil)
    Amplification::Request.new(me, post).act(platform: "linkedin", kind: kind, body: body)
  end

  def balance
    UserPointBalance.find_by(user: me, workspace: workspace)&.total_earned.to_i
  end

  it "reshares as the member, keeps LinkedIn's id as proof and credits 3 points", :aggregate_failures do
    reshare = stub_request(:post, reshare_url)
              .with(body: hash_including("author" => "urn:li:person:me1", "reshareContext" => { "parent" => "urn:li:activity:7000" }))
              .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:55" })
    action = request_action

    described_class.perform_now(action.id)

    expect(reshare).to have_been_requested.once
    expect(action.reload).to have_attributes(status: "verified", proof_id: "urn:li:share:55", target_post_id: "urn:li:activity:7000")
    expect(action.verified_at).to be_present
    expect(balance).to eq(3)
    expect(PointEntry.find_by(key: "amplification_action:#{action.id}")).to have_attributes(kind: "amplification_repost", points: 3)
    expect(post.amplification_participants.pluck(:user_id)).to eq([me.id])
  end

  it "sends only the comment's own text with a comment" do
    comment = stub_request(:post, "https://api.linkedin.com/rest/socialActions/urn%3Ali%3Aactivity%3A7000/comments")
              .with(body: hash_including("message" => { "text" => "Useful numbers" }))
              .to_return(status: 201, body: "", headers: { "x-restli-id" => "c1" })

    described_class.perform_now(request_action("comment", body: "  Useful numbers ").id)

    expect(comment).to have_been_requested.once
    expect(balance).to eq(2)
  end

  it "never sends twice, even when the job runs again" do
    reshare = stub_request(:post, reshare_url).to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:55" })
    action = request_action

    2.times { described_class.perform_now(action.id) }

    expect(reshare).to have_been_requested.once
    expect(balance).to eq(3)
  end

  it "marks a refusal as failed, credits nothing, and lets the member try again" do
    stub_request(:post, reshare_url).to_return(status: 422, body: '{"message":"Cannot reshare this post"}')
    action = request_action

    described_class.perform_now(action.id)

    expect(action.reload.status).to eq("failed")
    expect(action.error_message).to be_present
    expect(balance).to eq(0)
    expect(request_action.id).to eq(action.id)
    expect(action.reload.status).to eq("pending")
  end

  it "leaves a lost answer unconfirmed and refuses to resend it" do
    reshare = stub_request(:post, reshare_url).to_timeout
    action = request_action

    described_class.perform_now(action.id)

    expect(action.reload.status).to eq("unconfirmed")
    expect(balance).to eq(0)
    expect { request_action }.to raise_error(Amplification::Request::Refused, /may already have gone through/)
    expect(reshare).to have_been_requested.once
  end

  it "refuses an action already confirmed" do
    stub_request(:post, reshare_url).to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:55" })
    described_class.perform_now(request_action.id)

    expect { request_action }.to raise_error(Amplification::Request::Refused, "You already did that.")
  end

  it "sends nothing when the account was disconnected after the click" do
    reshare = stub_request(:post, reshare_url)
    action = request_action
    my_account.update!(status: :inactive)

    described_class.perform_now(action.id)

    expect(reshare).not_to have_been_requested
    expect(action.reload).to have_attributes(status: "failed", error_message: /no longer connected/)
  end

  it "sends nothing when the module was turned off after the click" do
    reshare = stub_request(:post, reshare_url)
    action = request_action
    allow(FeatureFlagService).to receive(:evaluate).and_return(Api::V1::PlanFeaturesController::MODULE_FLAGS.index_with(true)
                                                                 .merge("amplify" => false))

    described_class.perform_now(action.id)

    expect(reshare).not_to have_been_requested
    expect(action.reload.status).to eq("failed")
  end

  it "sends nothing for a member who left the workspace" do
    reshare = stub_request(:post, reshare_url)
    action = request_action
    WorkspaceMembership.find_by(user: me, workspace: workspace).update!(status: :inactive)

    described_class.perform_now(action.id)

    expect(reshare).not_to have_been_requested
    expect(action.reload.status).to eq("failed")
  end

  def connect_bluesky(did, pds)
    account = create(:social_account, workspace: workspace, user: me, platform_name: "bluesky", external_id: did)
    account.integration.update!(token_expires_at: 1.day.from_now, scopes: Bluesky::OAuthService::SCOPE.split,
                                refresh_token: [Bluesky::OAuthService.new.private_pem, "refresh"].to_json)
    allow(Bluesky::OAuthService).to receive(:discover).with(did).and_return([pds, "me.bsky.social"])
  end

  def stub_bluesky_lookup(handle, author, uri)
    stub_request(:get, "#{Bluesky::Posts::APPVIEW}/com.atproto.identity.resolveHandle").with(query: { handle: handle })
                                                                                       .to_return(body: { did: author }.to_json)
    stub_request(:get, "#{Bluesky::Posts::APPVIEW}/app.bsky.feed.getPosts").with(query: { uris: uri })
                                                                           .to_return(body: { posts: [{ uri: uri, cid: "bafy" }] }.to_json)
  end

  it "finds the at:// address of a Bluesky link before liking it", :aggregate_failures do
    did = "did:plc:#{"a" * 24}"
    pds = "https://demo.us-east.host.bsky.network"
    uri = "at://did:plc:#{"b" * 24}/app.bsky.feed.post/3lbz2xk7q2c2p"
    link = "https://bsky.app/profile/author.bsky.social/post/3lbz2xk7q2c2p"
    bsky_post = AmplificationPost.create!(workspace: workspace, submitted_by: submitter, platform: "bluesky",
                                          original_post_id: link, post_url: link)
    connect_bluesky(did, pds)
    stub_bluesky_lookup("author.bsky.social", "did:plc:#{"b" * 24}", uri)
    like = stub_request(:post, "#{pds}/xrpc/com.atproto.repo.createRecord")
           .to_return(body: { uri: "at://#{did}/app.bsky.feed.like/3lc", cid: "c" }.to_json)
    action = Amplification::Request.new(me, bsky_post).act(platform: "bluesky", kind: "like")

    described_class.perform_now(action.id)

    expect(like).to have_been_requested.once
    expect(action.reload).to have_attributes(status: "verified", target_post_id: uri, proof_id: "at://#{did}/app.bsky.feed.like/3lc")
    expect(balance).to eq(1)
  end
end
