# frozen_string_literal: true

require "rails_helper"

RSpec.describe CompanyInbox do
  let(:integration) { double(access_token: "fixture", platform_settings: { "pds" => "https://test.host.bsky.network" }) }
  let(:box) { double(external_id: "42", social_account: double(integration: integration, handle: "company")) }
  let(:thread) { double(external_id: "77", peer: "other") }
  let(:timestamp) { Time.current.iso8601 }

  it "never enables a LinkedIn Page using personal credentials" do
    expect(CompanyMailbox).not_to be_eligible(double(platform: "linkedin"))
    expect { CompanyMailbox.new(platform: "linkedin").adapter }.to raise_error(ArgumentError)
  end

  it "requires the selected company identity, correct channel and separate write scope" do
    workspace = create(:workspace)
    channel = create(:social_account, workspace: workspace, user: workspace.owner, platform_name: "youtube", account_type: "organization")
    stub_const("ENV", ENV.to_h.merge("COMPANY_DM_READ_ACCOUNTS" => channel.id, "COMPANY_DM_WRITE_ACCOUNTS" => channel.id))
    channel.integration.update!(platform_settings: { "channel_id" => "wrong" }, scopes: Youtube::OAuthService::SCOPES)
    expect(CompanyMailbox).not_to be_eligible(channel)
    channel.integration.update!(platform_settings: { "channel_id" => channel.external_id })
    expect(CompanyMailbox).to be_eligible(channel)
    mailbox = CompanyMailbox.new(social_account: channel, platform: "youtube")
    expect(mailbox).not_to be_writable
    channel.integration.update!(scopes: CompanyMailbox.requested(channel))
    expect(mailbox).to be_writable
    channel.update!(account_type: "personal")
    expect(CompanyMailbox).not_to be_eligible(channel)
  end

  it "uses the top-level YouTube comment, not the thread ID, for replies" do
    allow(Youtube::OAuthService).to receive(:access_token).with(integration).and_return("fixture")
    adapter = CompanyInbox::Youtube.new(box)
    comment = { id: "77", snippet: { authorDisplayName: "visitor", textDisplay: "Hello", publishedAt: timestamp } }
    item = { id: "88", snippet: { channelId: "42", topLevelComment: comment, totalReplyCount: 1 } }
    stub_request(:get, "#{Youtube::OAuthService::API}/commentThreads")
      .with(query: hash_including("allThreadsRelatedToChannelId" => "42"))
      .to_return(body: { items: [item] }.to_json)
    events, cursor = adapter.page({})
    expect(events.first).to include(thread: "77", direction: "inbound")
    stub_request(:get, "#{Youtube::OAuthService::API}/comments")
      .with(query: hash_including("parentId" => "77"))
      .to_return(body: { items: [] }.to_json)
    expect(adapter.page(cursor)).to eq([[], {}])
    stub_request(:post, "#{Youtube::OAuthService::API}/comments?part=snippet")
      .with(body: { snippet: { parentId: "77", textOriginal: "Hi" } }.to_json).to_return(body: '{"id":"reply"}')
    expect(adapter.send_reply(thread, "Hi")).to eq("reply")
  end

  it "only imports a two-party Bluesky chat and sends via the authenticated PDS" do
    chat = { "id" => "77", "members" => %w[42 other].map { |id| { "did" => id } } }
    oauth = double
    session = double(token: "token", oauth: oauth)
    allow(Bluesky::Session).to receive(:new).and_return(double(connect!: session))
    adapter = CompanyInbox::Bluesky.new(box)
    allow(oauth).to receive(:signed)
      .with(:get, /listConvos$/, hash_including(chat: true))
      .and_return({ "convos" => [chat, chat.merge("status" => "request")] })
    message = { "sender" => { "did" => "other" }, "id" => "m", "text" => "Hi", "sentAt" => timestamp }
    allow(oauth).to receive(:signed).with(:get, /getMessages$/, hash_including(chat: true)).and_return({ "messages" => [message] })
    events, cursor = adapter.page(adapter.page({}).last)
    expect(cursor).to be_empty
    expect(events.sole).to include(direction: "inbound", peer: "other", text: "Hi")
    allow(oauth).to receive(:signed).with(:get, /getConvo$/, anything).and_return({ "convo" => chat })
    allow(oauth).to receive(:signed).with(:post, /sendMessage$/, hash_including(chat: true, token: "token")).and_return({ "id" => "sent" })
    expect(adapter.send_reply(thread, "Hello")).to eq("sent")
  end

  it "checks both Bluesky participants again before sending" do
    session = double(token: "token", oauth: double)
    allow(Bluesky::Session).to receive(:new).and_return(double(connect!: session))
    allow(session.oauth).to receive(:signed)
      .with(:get, /getConvo$/, anything)
      .and_return({ "convo" => { "id" => "77", "members" => %w[42 other third].map { |id| { "did" => id } } } })
    expect { CompanyInbox::Bluesky.new(box).send_reply(thread, "No") }.to raise_error(CompanyInbox::Reply::Refused)
  end

  it "imports mentions and nested Threads replies and publishes against the incoming post" do
    adapter = CompanyInbox::Threads.new(box)
    api = Threads::OAuthService::API
    post = { id: "77", username: "someone", timestamp: timestamp, text: "Hello" }
    stub_request(:get, "#{api}/me/mentions").with(query: hash_including("limit" => "50")).to_return(body: { data: [post] }.to_json)
    events, cursor = adapter.page({})
    expect(events.sole).to include(thread: "77", text: "Hello")
    stub_request(:get, "#{api}/me/threads").with(query: hash_including("fields" => "id")).to_return(body: '{"data":[{"id":"99"}]}')
    stub_request(:get, "#{api}/99/conversation").with(query: hash_including("limit" => "50")).to_return(body: { data: [post] }.to_json)
    expect(adapter.page(adapter.page(cursor).last)).to eq([events, {}])
    stub_request(:post, "#{api}/42/threads").with(body: hash_including("reply_to_id" => "77")).to_return(body: '{"id":"88"}')
    stub_request(:post, "#{api}/42/threads_publish").with(body: hash_including("creation_id" => "88")).to_return(body: '{"id":"89"}')
    expect(adapter.send_reply(thread, "Hi")).to eq("89")
  end
end
