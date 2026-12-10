# frozen_string_literal: true

require "rails_helper"

# Each network's one-click action, and the id each returns as proof.
RSpec.describe Social::EngagementDelivery do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }

  def account(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
  end

  def deliver(actor, kind, post:, body: nil)
    described_class.new(actor: actor, post: post, kind: kind, body: body).call
  end

  describe "LinkedIn" do
    let(:actor) { account("linkedin", external_id: "abc") }
    let(:post) { "urn:li:activity:7000" }

    it "likes as the member and returns the reaction id" do
      like = stub_request(:post, "https://api.linkedin.com/rest/reactions?actor=urn%3Ali%3Aperson%3Aabc")
             .with(body: { root: post, reactionType: "LIKE" }.to_json)
             .to_return(status: 201, body: { id: "urn:li:reaction:(urn:li:person:abc,#{post})" }.to_json,
                        headers: { "Content-Type" => "application/json" })

      expect(deliver(actor, "like", post: post)).to eq("urn:li:reaction:(urn:li:person:abc,#{post})")
      expect(like).to have_been_requested.once
    end

    it "comments and returns the comment id from x-restli-id" do
      comment = stub_request(:post, "https://api.linkedin.com/rest/socialActions/urn%3Ali%3Aactivity%3A7000/comments")
                .with(body: hash_including("actor" => "urn:li:person:abc", "object" => post, "message" => { "text" => "Worth a read" }))
                .to_return(status: 201, body: "", headers: { "x-restli-id" => "7000123" })

      expect(deliver(actor, "comment", post: post, body: "Worth a read")).to eq("7000123")
      expect(comment).to have_been_requested.once
    end

    it "reshares the post as the member" do
      reshare = stub_request(:post, "https://api.linkedin.com/rest/posts")
                .with(body: hash_including("author" => "urn:li:person:abc", "reshareContext" => { "parent" => post },
                                           "visibility" => "PUBLIC", "lifecycleState" => "PUBLISHED"))
                .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:99" })

      expect(deliver(actor, "repost", post: post)).to eq("urn:li:share:99")
      expect(reshare).to have_been_requested.once
    end

    it "raises when LinkedIn answers without an id" do
      stub_request(:post, "https://api.linkedin.com/rest/posts").to_return(status: 201, body: "")

      expect { deliver(actor, "repost", post: post) }.to raise_error(Social::PublishError)
    end

    it "lets a refusal through as a client error" do
      stub_request(:post, %r{api\.linkedin\.com/rest/reactions}).to_return(status: 403, body: '{"message":"Not enough permissions"}')

      expect { deliver(actor, "like", post: post) }.to raise_error(Faraday::ForbiddenError)
    end
  end

  describe "X", :x_on_plan do
    let(:actor) { account("twitter", external_id: "42") }

    it "reposts and proves it with the reposted post" do
      retweet = stub_request(:post, "https://api.x.com/2/users/42/retweets")
                .with(body: { tweet_id: "1800" }.to_json)
                .to_return(status: 200, body: { data: { retweeted: true, rest_id: "1801" } }.to_json,
                           headers: { "Content-Type" => "application/json" })

      expect(deliver(actor, "repost", post: "1800")).to eq("retweeted:1801")
      expect(retweet).to have_been_requested.once
    end

    it "does not call a repost confirmed unless X says so" do
      stub_request(:post, "https://api.x.com/2/users/42/retweets")
        .to_return(status: 200, body: { data: { retweeted: false } }.to_json, headers: { "Content-Type" => "application/json" })

      expect { deliver(actor, "repost", post: "1800") }.to raise_error(Social::PublishError, /not confirmed/)
    end
  end

  describe "Threads" do
    let(:actor) { account("threads", external_id: "123") }

    before { actor.integration.update!(token_expires_at: 40.days.from_now) }

    it "reposts through the media's repost edge" do
      repost = stub_request(:post, "#{Threads::OAuthService::API}/1789/repost")
               .with(body: hash_including("access_token" => actor.integration.access_token))
               .to_return(body: { id: "1790" }.to_json)

      expect(deliver(actor, "repost", post: "1789")).to eq("1790")
      expect(repost).to have_been_requested.once
    end

    it "refuses likes and replies, which the API does not offer" do
      expect { deliver(actor, "like", post: "1789") }.to raise_error(Social::PublishError, /only supports reposts/)
      expect { deliver(actor, "comment", post: "1789", body: "Hi") }.to raise_error(Social::PublishError)
    end
  end

  describe "Bluesky" do
    let(:did) { "did:plc:#{"a" * 24}" }
    let(:pds) { "https://demo.us-east.host.bsky.network" }
    let(:target) { "at://did:plc:#{"b" * 24}/app.bsky.feed.post/3lbz2xk7q2c2p" }
    let(:actor) do
      account("bluesky", external_id: did).tap do |a|
        a.integration.update!(platform_settings: { did: did }, token_expires_at: 1.day.from_now,
                              refresh_token: [Bluesky::OAuthService.new.private_pem, "refresh"].to_json)
      end
    end

    before do
      allow(Bluesky::OAuthService).to receive(:discover).with(did).and_return([pds, "me.bsky.social"])
      stub_request(:get, "#{Bluesky::Posts::APPVIEW}/app.bsky.feed.getPosts").with(query: { uris: target })
                                                                             .to_return(body: { posts: [{ uri: target, cid: "bafycid" }] }.to_json)
    end

    def create_record(collection, &)
      stub_request(:post, "#{pds}/xrpc/com.atproto.repo.createRecord").with do |request|
        body = JSON.parse(request.body)
        body["repo"] == did && body["collection"] == collection && (!block_given? || yield(body["record"]))
      end.to_return(body: { uri: "at://#{did}/#{collection}/3lc", cid: "x" }.to_json)
    end

    it "likes the post it looked up, signed with DPoP" do
      like = create_record("app.bsky.feed.like") { |record| record["subject"] == { "uri" => target, "cid" => "bafycid" } }

      expect(deliver(actor, "like", post: target)).to eq("at://#{did}/app.bsky.feed.like/3lc")
      expect(like.with(headers: { "Authorization" => /\ADPoP /, "DPoP" => /./ })).to have_been_requested.once
    end

    it "reposts" do
      repost = create_record("app.bsky.feed.repost") { |record| record.dig("subject", "cid") == "bafycid" }

      expect(deliver(actor, "repost", post: target)).to eq("at://#{did}/app.bsky.feed.repost/3lc")
      expect(repost).to have_been_requested.once
    end

    it "replies in the post's thread" do
      reply = create_record("app.bsky.feed.post") do |record|
        record["text"] == "Great thread" && record.dig("reply", "root", "uri") == target && record.dig("reply", "parent", "cid") == "bafycid"
      end

      expect(deliver(actor, "comment", post: target, body: "Great thread")).to eq("at://#{did}/app.bsky.feed.post/3lc")
      expect(reply).to have_been_requested.once
    end

    it "refuses a post it cannot find" do
      stub_request(:get, "#{Bluesky::Posts::APPVIEW}/app.bsky.feed.getPosts").with(query: { uris: target })
                                                                             .to_return(body: { posts: [] }.to_json)

      expect { deliver(actor, "like", post: target) }.to raise_error(Social::PublishError, /could not find/)
    end
  end

  it "resolves a bsky.app link to its at:// address" do
    stub_request(:get, "#{Bluesky::Posts::APPVIEW}/com.atproto.identity.resolveHandle").with(query: { handle: "olli.social" })
                                                                                       .to_return(body: { did: "did:plc:#{"c" * 24}" }.to_json)

    expect(Bluesky::Posts.uri_for("https://bsky.app/profile/olli.social/post/3lbz2xk7q2c2p"))
      .to eq("at://did:plc:#{"c" * 24}/app.bsky.feed.post/3lbz2xk7q2c2p")
    expect(Bluesky::Posts.uri_for("https://example.com/post/1")).to be_nil
  end
end
