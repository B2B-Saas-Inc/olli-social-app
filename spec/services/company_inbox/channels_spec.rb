# frozen_string_literal: true

require "rails_helper"

RSpec.describe CompanyInbox::Channels do
  let(:now) { Time.current.change(usec: 0) }
  let(:graph) { Meta::OAuthService.graph_url }
  let(:did) { "did:plc:#{"a" * 24}" }
  let(:visitor) { { did: "did:plc:#{"b" * 24}", handle: "visitor.test" } }
  let(:view) { Bluesky::Posts::APPVIEW }
  let(:client) { instance_double(Linkedin::ApiClient) }
  let(:comment) { "urn:li:comment:(urn:li:activity:9,123)" }

  def mailbox(platform, id = "brand", **account)
    integration = Integration.new(access_token: "fixture-token")
    CompanyMailbox.new(platform: platform, external_id: id, social_account: SocialAccount.new(integration: integration, **account))
  end

  def at(key) = "at://#{did}/app.bsky.feed.post/#{key}"

  it "groups a Facebook Page's comments by top-level comment and replies under it as the Page", :aggregate_failures do
    adapter = CompanyInbox::MetaComments.new(mailbox("facebook", access_token: "page-token"))
    stub_request(:get, "#{graph}/brand/published_posts").with(query: hash_including("limit" => "25"))
                                                        .to_return(body: { data: [{ id: "p1", message: "Launch day",
                                                                                    permalink_url: "https://fb.test/p1" }] }.to_json)
    events, cursor = adapter.page({})
    expect(events).to be_empty
    expect(cursor).to eq("posts" => [["p1", "Launch day", "https://fb.test/p1"]])
    rows = [
      { id: "c2", from: { id: "brand", name: "Brand" }, message: "Thanks", created_time: now.iso8601, parent: { id: "c1" } },
      { id: "c1", from: { id: "u1", name: "Visitor" }, message: "Congrats", created_time: (now - 60).iso8601 }
    ]
    stub_request(:get, "#{graph}/p1/comments").with(query: hash_including("filter" => "stream")).to_return(body: { data: rows }.to_json)
    events, cursor = adapter.page(cursor)
    expect(cursor).to eq({})
    expect(events.pluck(:thread, :direction, :peer, :root)).to eq([["c1", "outbound", "Comment", false], ["c1", "inbound", "Visitor", true]])
    expect(events.last).to include(title: "Launch day", url: "https://fb.test/p1", sender: "Visitor", text: "Congrats")
    reply = stub_request(:post, "#{graph}/c1/comments").with(body: { message: "Hi" }, headers: { "Authorization" => "Bearer page-token" })
                                                       .to_return(body: '{"id":"c3"}')
    expect(adapter.send_reply(CompanyConversation.new(external_id: "c1"), "Hi")).to eq("c3")
    expect(reply).to have_been_requested.once
  end

  it "reads Instagram comments with their replies and answers through the replies edge" do
    allow(Instagram::ConnectionToken).to receive(:call).and_return("ig-token")
    adapter = CompanyInbox::MetaComments.new(mailbox("instagram", handle: "brand_ig"))
    media = [{ id: "m1", caption: "New in", permalink: "https://ig.test/m1", comments_count: 2 }, { id: "m2", comments_count: 0 }]
    stub_request(:get, "#{graph}/brand/media").with(query: hash_including("limit" => "25")).to_return(body: { data: media }.to_json)
    _, cursor = adapter.page({})
    expect(cursor.fetch("posts").map(&:first)).to eq(["m1"])
    row = { id: "c1", text: "Love it", username: "fan", timestamp: now.iso8601,
            replies: { data: [{ id: "c2", text: "Thank you", username: "brand_ig", timestamp: now.iso8601 }] } }
    stub_request(:get, "#{graph}/m1/comments").with(query: hash_including("limit" => "50")).to_return(body: { data: [row] }.to_json)
    events, cursor = adapter.page(cursor)
    expect(cursor).to eq({})
    expect(events.pluck(:thread, :external_id, :direction)).to eq([%w[c1 c1 inbound], %w[c1 c2 outbound]])
    stub_request(:post, "#{graph}/c1/replies").with(body: { message: "Hi" }).to_return(body: '{"id":"c3"}')
    expect(adapter.send_reply(CompanyConversation.new(external_id: "c1"), "Hi")).to eq("c3")
  end

  it "reads replies to the account's own Bluesky posts and skips removed ones" do
    account = SocialAccount.new(platform: "bluesky")
    adapter = CompanyInbox::BlueskyReplies.new(CompanyMailbox.new(platform: "bluesky", external_id: did, social_account: account))
    feed = [
      { post: { uri: at("3kaaaaaaaaaa2"), author: { did: did }, replyCount: 1, record: { text: "Hello world" } } },
      { post: { uri: at("3kaaaaaaaaaa3"), author: { did: did }, replyCount: 0, record: { text: "Quiet" } } }
    ]
    stub_request(:get, "#{view}/app.bsky.feed.getAuthorFeed").with(query: hash_including("actor" => did)).to_return(body: { feed: feed }.to_json)
    _, cursor = adapter.page({})
    expect(cursor.fetch("posts").sole).to eq([at("3kaaaaaaaaaa2"), "Hello world", "https://bsky.app/profile/#{did}/post/3kaaaaaaaaaa2"])
    top = { uri: "at://#{visitor[:did]}/app.bsky.feed.post/3kbbbbbbbbbb2", author: visitor, record: { text: "Nice", createdAt: now.iso8601 } }
    own = { uri: at("3kaaaaaaaaaa4"), author: { did: did, handle: "brand.test" }, record: { text: "Thanks", createdAt: now.iso8601 } }
    thread = { replies: [{ post: top, replies: [{ post: own }, { notFound: true }] }, { blocked: true }] }
    stub_request(:get, "#{view}/app.bsky.feed.getPostThread").with(query: hash_including("uri" => at("3kaaaaaaaaaa2")))
                                                             .to_return(body: { thread: thread }.to_json)
    events, cursor = adapter.page(cursor)
    expect(cursor).to eq({})
    expect(events.pluck(:thread, :direction, :peer)).to eq([[top[:uri], "inbound", "visitor.test"], [top[:uri], "outbound", "Reply"]])
    delivery = instance_double(Social::EngagementDelivery, call: "at://sent")
    allow(Social::EngagementDelivery).to receive(:new).with(actor: account, post: top[:uri], kind: "comment", body: "Hi").and_return(delivery)
    expect(adapter.send_reply(CompanyConversation.new(external_id: top[:uri]), "Hi")).to eq("at://sent")
  end

  it "reads first-level comments on the LinkedIn Page's posts and replies as the Page" do
    allow(Linkedin::ApiClient).to receive(:new).and_return(client)
    adapter = CompanyInbox::LinkedinComments.new(mailbox("linkedin", "42"))
    allow(client).to receive(:get).with("/rest/posts", params: hash_including(author: "urn:li:organization:42", q: "author"))
                                  .and_return("elements" => [{ "id" => "urn:li:share:7", "commentary" => "We are hiring" }])
    _, cursor = adapter.page({})
    expect(cursor).to eq("posts" => [["urn:li:share:7", "We are hiring"]])
    rows = [
      { "commentUrn" => comment, "actor" => "urn:li:person:abc", "message" => { "text" => "Interested" },
        "created" => { "time" => now.to_i * 1000 } },
      { "commentUrn" => "urn:li:comment:(urn:li:activity:9,124)", "parentComment" => comment, "actor" => "urn:li:person:def",
        "message" => { "text" => "Nested" }, "created" => { "time" => now.to_i * 1000 } }
    ]
    allow(client).to receive(:get).with("/rest/socialActions/urn%3Ali%3Ashare%3A7/comments", params: { count: 50, start: 0 })
                                  .and_return("elements" => rows)
    events, cursor = adapter.page(cursor)
    expect(cursor).to eq({})
    expect(events.sole).to include(thread: comment, direction: "inbound", text: "Interested", title: "We are hiring", occurred_at: now)
    body = { actor: "urn:li:organization:42", object: "urn:li:activity:9", parentComment: comment, message: { text: "Hi" } }
    allow(client).to receive(:post).with("/rest/socialActions/urn%3Ali%3Aactivity%3A9/comments", body: body).and_return("id" => "125")
    expect(adapter.send_reply(CompanyConversation.new(external_id: comment), "Hi")).to eq("125")
  end
end
