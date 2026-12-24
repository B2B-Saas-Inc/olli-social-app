# frozen_string_literal: true

require "rails_helper"

# A keyword comment to a delivered link, from Meta's signed notification on.
RSpec.describe "Comment campaigns", :aggregate_failures, type: :request do
  include_context "with every module on"
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:headers) { auth_headers_for(admin) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/comment_campaigns" }
  let(:graph) { Meta::OAuthService.graph_url }
  let(:platform) { "instagram" }
  let(:account) do
    create(:social_account, workspace: workspace, user: admin, platform_name: platform, account_type: "organization",
                            handle: "olli", access_token: ("page-token" if platform == "facebook")).tap do |row|
      row.integration.update!(scopes: CommentCampaign::SCOPES.fetch(platform) + ["pages_manage_engagement"])
    end
  end
  let(:campaign) { campaign! }
  let!(:sends) do
    stub_request(:post, "#{graph}/#{account.external_id}/messages")
      .to_return(body: { recipient_id: "person-1", message_id: "out" }.to_json)
  end

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("COMPANY_DM_WRITE_ACCOUNTS", "").and_return(account.id)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("FACEBOOK_APP_SECRET").and_return("fixture-signing-key")
  end

  def campaign!(**overrides)
    workspace.comment_campaigns.create!({ name: "Guide", social_account: account, created_by: admin, keywords: ["guide"],
                                          message: "Here it is:", link_url: "https://example.com/guide",
                                          opening_message: "Reply YES and I'll send it.",
                                          follow_message: "We'd love a follow. Reply and I'll send the link either way.",
                                          enabled: true, enabled_at: 1.hour.ago }.merge(overrides))
  end

  def notify(entry, secret: "fixture-signing-key")
    entry = { id: account.external_id, time: Time.current.to_i }.merge(entry)
    raw = { object: platform == "facebook" ? "page" : "instagram", entry: [entry] }.to_json
    signature = "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", secret, raw)}"
    perform_enqueued_jobs do
      post "/v1/webhooks/company_inbox/meta", params: raw,
                                              headers: { "CONTENT_TYPE" => "application/json", "X-Hub-Signature-256" => signature }
    end
  end

  def comments(text, id: "c1", username: "sam", **extra)
    value = { id: id, text: text, from: { id: "person-1", username: username }, media: { id: "post-1" } }.merge(extra)
    notify({ changes: [{ field: "comments", value: value }] })
  end

  def replies(text = "yes", mid: "in-1")
    notify({ messaging: [{ sender: { id: "person-1" }, recipient: { id: account.external_id }, message: { mid: mid, text: text } }] })
  end

  def follow_status(value)
    stub_request(:get, "#{graph}/person-1").with(query: { fields: "is_user_follow_business" })
                                           .to_return(body: { is_user_follow_business: value }.to_json)
  end

  def sent(recipient, text)
    a_request(:post, "#{graph}/#{account.external_id}/messages").with(body: { recipient: recipient, message: { text: text } }.to_json)
  end

  it "answers a keyword comment with one private message holding the link, and a public reply" do
    campaign.update!(public_reply: "Check your DMs!", asks: %w[like send])
    public_reply = stub_request(:post, "#{graph}/c1/replies").with(body: { message: "Check your DMs!" }).to_return(body: { id: "r1" }.to_json)
    2.times { comments("GUIDE please!") }

    text = "Here it is:\n\nhttps://example.com/guide\n\nIf you can, please like the post and send it to a friend."
    expect(sent({ comment_id: "c1" }, text)).to have_been_made.once
    expect(public_reply).to have_been_requested.once
    expect(campaign.contacts.sole).to have_attributes(status: "delivered", name: "sam", followed: nil)
  end

  it "words the public reply from the choices in braces" do
    campaign.update!(public_reply: "{Sent|{Just|Only just} sent it}! Check your DMs.")
    wordings = ["Sent", "Just sent it", "Only just sent it"].map { |start| "#{start}! Check your DMs." }
    posted = []
    stub_request(:post, "#{graph}/c1/replies").to_return do |request|
      posted << Rack::Utils.parse_query(request.body)["message"]
      { body: { id: "r1" }.to_json }
    end
    comments("guide")
    expect(posted.size).to eq(1)
    expect(wordings).to include(posted.first)
    expect(Array.new(200) { CommentCampaigns::Spintax.spin(campaign.public_reply) }.uniq).to match_array(wordings)
  end

  it "refuses a public reply with an unmatched brace" do
    campaign.public_reply = "{Sent|Just sent it! Check your DMs."
    expect(campaign).not_to be_valid
    expect(campaign.errors.full_messages).to eq(["Public reply has a { or } without its pair"])
  end

  it "ignores other words, replies to comments, its own comments and unsigned notifications" do
    campaign
    comments("I need guidance")
    comments("guide", parent_id: "c0")
    comments("guide", username: "Olli")
    notify({ changes: [{ field: "comments", value: { id: "c2", text: "guide", from: { id: "x", username: "x" } } }] }, secret: "wrong")
    expect(response).to have_http_status(:forbidden)
    expect(CommentCampaignContact.count).to eq(0)
    expect(sends).not_to have_been_requested
  end

  it "messages one person once, however often they comment" do
    campaign
    comments("guide", id: "c1")
    comments("guide", id: "c2")
    expect(sends).to have_been_requested.once
  end

  it "keeps a one-post campaign to its post and prefers it to one for every post" do
    everywhere = campaign
    one_post = campaign!(name: "One post", post_external_id: "post-1")
    comments("guide")
    comments("guide", id: "c2", username: "kit", media: { id: "post-2" })
    expect(one_post.contacts.pluck(:name)).to eq(["sam"])
    expect(everywhere.contacts.pluck(:name)).to eq(["kit"])
  end

  it "waits for a reply, then sends the link at once to a follower" do
    campaign.update!(asks: ["follow"])
    follow_status(true)
    comments("guide")
    expect(campaign.contacts.sole.status).to eq("awaiting_reply")
    replies
    expect(sent({ comment_id: "c1" }, "Reply YES and I'll send it.")).to have_been_made.once
    expect(sent({ id: "person-1" }, "Here it is:\n\nhttps://example.com/guide")).to have_been_made.once
    expect(campaign.contacts.sole).to have_attributes(status: "delivered", followed: true, replied_at: be_present)
  end

  it "asks someone who does not follow once, then sends the link whatever they do" do
    campaign.update!(asks: ["follow"])
    follow_status(false)
    comments("guide")
    2.times { replies(mid: "in-1") } # Meta can deliver a notification twice.
    expect(campaign.contacts.sole).to have_attributes(status: "awaiting_follow", followed: false)
    expect(sent({ id: "person-1" }, campaign.follow_message)).to have_been_made.once
    replies("done", mid: "in-2")
    expect(campaign.contacts.sole).to have_attributes(status: "delivered", followed: false)
  end

  it "sends the link when Instagram will not say whether they follow" do
    campaign.update!(asks: ["follow"])
    stub_request(:get, "#{graph}/person-1").with(query: hash_including({})).to_return(status: 400, body: { error: { code: 230 } }.to_json)
    comments("guide")
    replies
    expect(campaign.contacts.sole).to have_attributes(status: "delivered", followed: nil)
  end

  it "stops when the person says stop" do
    campaign.update!(wait_for_reply: true)
    comments("guide")
    replies("STOP")
    replies("hello", mid: "in-2")
    expect(campaign.contacts.sole.status).to eq("opted_out")
    expect(sends).to have_been_requested.once
  end

  it "never repeats a message Meta did not confirm" do
    refused = stub_request(:post, "#{graph}/#{account.external_id}/messages").to_timeout
    campaign
    comments("guide")
    CommentCampaignJob.perform_now(campaign.contacts.sole.id)
    expect(campaign.contacts.sole).to have_attributes(status: "failed", error: CommentCampaignContact::UNCERTAIN)
    expect(refused).to have_been_requested.once
  end

  it "returns a rate-limited message to the queue" do
    stub_request(:post, "#{graph}/#{account.external_id}/messages").to_return(status: 400, body: { error: { code: 613 } }.to_json)
    contact = campaign.contacts.create!(social_account: account, comment_id: "c1", author_key: "sam", commented_at: Time.current)
    expect { CommentCampaignJob.perform_now(contact.id) }.to have_enqueued_job(CommentCampaignJob).with(contact.id)
    expect(contact.reload.status).to eq("pending")
  end

  it "sends nothing while the campaign is off or the module is closed" do
    campaign.update!(enabled: false)
    comments("guide")
    campaign.update!(enabled: true)
    allow(FeatureFlagService).to receive(:flags_for).and_return({})
    comments("guide")
    expect(sends).not_to have_been_requested
  end

  it "picks up a missed comment, but none from before it was turned on" do
    campaign.update!(post_external_id: "post-1")
    rows = [{ id: "new", text: "guide", username: "sam", timestamp: 1.minute.ago.iso8601 },
            { id: "old", text: "guide", username: "kit", timestamp: 2.hours.ago.iso8601 }]
    stub_request(:get, "#{graph}/post-1/comments").with(query: hash_including({})).to_return(body: { data: rows }.to_json)
    perform_enqueued_jobs { 2.times { CommentCampaignSweepJob.perform_later } }
    expect(campaign.contacts.sole).to have_attributes(comment_id: "new", status: "delivered")
    expect(sends).to have_been_requested.once
  end

  describe "on a Facebook Page" do
    let(:platform) { "facebook" }

    it "answers a top-level comment and only asks for a follow, which Facebook cannot check" do
      campaign.update!(asks: ["follow"])
      value = { item: "comment", verb: "add", comment_id: "p_1", post_id: "p", parent_id: "p", message: "Guide",
                from: { id: "u1", name: "Sam" }, created_time: Time.current.to_i }
      notify({ changes: [{ field: "feed", value: value }] })
      expect(sent({ comment_id: "p_1" }, "Here it is:\n\nhttps://example.com/guide\n\nIf you can, please follow us.")).to have_been_made.once
      expect(campaign.contacts.sole.status).to eq("delivered")
    end
  end

  describe "setting one up" do
    let(:input) do
      { name: "Guide", social_account_id: account.id, keywords: [" Guide ", "guide"], message: "Here:", link_url: "https://example.com" }
    end

    it "is created off, then turned on with notifications that keep the fields already set" do
      post base, params: { comment_campaign: input }, headers: headers, as: :json
      expect(response).to have_http_status(:created)
      data = response.parsed_body["data"]
      expect(data["attributes"]).to include("enabled" => false, "keywords" => ["Guide"], "problems" => [])

      allow(ENV).to receive(:[]).with("FACEBOOK_APP_ID").and_return("app")
      endpoint = "#{graph}/#{account.external_id}/subscribed_apps"
      stub_request(:get, endpoint).to_return(body: { data: [{ id: "app", subscribed_fields: ["mentions"] }] }.to_json)
      subscribed = stub_request(:post, endpoint).with(body: { subscribed_fields: "mentions,comments,messages" })
                                                .to_return(body: { success: true }.to_json)
      post "#{base}/#{data["id"]}/enable", headers: headers
      expect(response.parsed_body.dig("data", "attributes", "enabled")).to be(true)
      expect(subscribed).to have_been_requested.once
    end

    it "says what is missing instead of turning on" do
      account.integration.update!(scopes: ["instagram_basic"])
      row = campaign!(enabled: false)
      post "#{base}/#{row.id}/enable", headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "message")).to include("allow access to comments and messages")
    end

    it "lets members read, not change, and hides other workspaces" do
      member = create(:workspace_membership, workspace: workspace).user
      get "#{base}/#{campaign.id}/contacts", headers: auth_headers_for(member)
      expect(response).to have_http_status(:ok)
      patch "#{base}/#{campaign.id}", params: { comment_campaign: { name: "X" } }, headers: auth_headers_for(member), as: :json
      expect(response).to have_http_status(:forbidden)

      other = create(:workspace)
      get "/v1/workspaces/#{other.slug}/comment_campaigns/#{campaign.id}", headers: auth_headers_for(other.owner)
      expect(response).to have_http_status(:not_found)
      stranger = create(:social_account, workspace: other, user: other.owner, platform_name: "instagram")
      post base, params: { comment_campaign: input.merge(social_account_id: stranger.id) }, headers: headers, as: :json
      expect(response).to have_http_status(:not_found)
    end

    it "refuses an unsafe link and a message Instagram would not accept" do
      [{ link_url: "javascript:alert(1)" }, { message: "a" * 1000 }].each do |bad|
        post base, params: { comment_campaign: input.merge(bad) }, headers: headers, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end
end
