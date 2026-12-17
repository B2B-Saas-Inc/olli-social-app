# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Inbox comments and personal mailboxes", type: :request do
  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.workspace_memberships.sole }
  let(:headers) { auth_headers_for(workspace.owner) }
  let(:base) { "/v1/workspaces/#{workspace.id}/inbox" }
  let(:graph) { Meta::OAuthService.graph_url }

  before do
    allow(FeatureFlagService).to receive(:flags_for).and_return("social_inbox" => true, "company_social_inbox" => true)
  end

  def cards(scope = nil, as: headers)
    get "#{base}/mailboxes", params: { scope: scope }.compact, headers: as
    response.parsed_body.fetch("data")
  end

  describe "a company Page with no operator approval for private messages" do
    let!(:page) do
      create(:social_account, workspace: workspace, user: workspace.owner, platform_name: "facebook",
                              account_type: "organization", access_token: "page-token", name: "Brand")
    end

    before { page.integration.update!(scopes: %w[pages_messaging pages_read_engagement pages_read_user_content]) }

    def sync_one_comment
      post_row = { id: "p1", message: "Launch day", permalink_url: "https://fb.test/p1" }
      stub_request(:get, "#{graph}/#{page.external_id}/published_posts").with(query: hash_including({})).to_return(body: { data: [post_row] }.to_json)
      from = { id: "u1", name: "Visitor", picture: { data: { url: "https://img.test/visitor.jpg" } } }
      comment = { id: "c1", from: from, message: "Congrats", created_time: 1.minute.ago.iso8601 }
      stub_request(:get, "#{graph}/p1/comments").with(query: hash_including({})).to_return(body: { data: [comment] }.to_json)
      CompanyInboxSyncJob.perform_now(CompanyMailbox.sole.id)
    end

    it "names the next step instead of a bare setup notice" do
      card = cards.find { |row| row["platform"] == "facebook" }
      expect(card).to include("state" => "ready", "status" => "Ready. Choose who can review it, then save.", "channels" => ["comments"])
      expect(card.fetch("notes")).to eq(["Comments only. Olli can't read Facebook private messages yet."])
      expect(cards.find { |row| row["platform"] == "youtube" }).to include("state" => "missing")
    end

    it "explains a network whose only channel is private messages" do
      x = create(:social_account, workspace: workspace, user: workspace.owner, platform_name: "twitter", account_type: "organization")
      x.integration.update!(platform_settings: { "user_id" => x.external_id }, scopes: %w[tweet.read tweet.write])
      card = cards.find { |row| row["platform"] == "twitter" }
      expect(card).to include("state" => "blocked", "configurable" => false, "notes" => [])
      expect(card.fetch("status")).to eq("Olli can't read X private messages yet. They open up once X approves Olli for them.")
    end

    it "names the broken connection for a Bluesky account rather than a missing approval" do
      sky = create(:social_account, workspace: workspace, user: workspace.owner, platform_name: "bluesky", account_type: "organization")
      sky.integration.update!(platform_settings: { "did" => "did:plc:someone-else" })
      card = cards.find { |row| row["platform"] == "bluesky" }
      expect(card).to include("state" => "blocked", "channels" => ["comments"])
      expect(card.fetch("status")).to eq("Reconnect this account in Settings > Integrations: the connection no longer matches it.")
    end

    it "says when the member who connected the account has lost access" do
      gone = create(:workspace_membership, workspace: workspace).user
      sky = create(:social_account, workspace: workspace, user: gone, platform_name: "bluesky", account_type: "organization")
      sky.integration.update!(platform_settings: { "did" => sky.external_id })
      gone.update!(disabled_at: Time.current)
      card = cards.find { |row| row["platform"] == "bluesky" }
      expect(card.fetch("status")).to start_with("The member who connected this account no longer has access.")
    end

    it "brings in comments on the Page's posts and posts a public reply once the Page may reply", :aggregate_failures do
      put "#{base}/mailboxes/#{page.id}", params: { confirm_company: true, readers: [admin.id], responders: [admin.id] }, headers: headers, as: :json
      expect(response).to have_http_status(:no_content)
      sync_one_comment
      get "#{base}/conversations", headers: headers
      thread = response.parsed_body.fetch("data").sole
      expect(thread).to include("peer" => "Visitor", "public_reply" => true, "title" => "Launch day", "url" => "https://fb.test/p1", "unread" => true)
      expect(thread).to include("name" => "Visitor", "avatar" => "https://img.test/visitor.jpg",
                                "preview" => { "text" => "Congrats", "outbound" => false })
      get "#{base}/conversations", params: { kind: "messages" }, headers: headers
      expect(response.parsed_body.fetch("data")).to be_empty
      expect(thread.fetch("reply_block")).to start_with("Replying needs one more permission")
      expect(cards.find { |row| row["platform"] == "facebook" }.fetch("notes")).to include("Review only. Replying needs one more permission.")

      page.integration.update!(scopes: page.integration.scopes + ["pages_manage_engagement"])
      reply = stub_request(:post, "#{graph}/c1/comments").with(body: { message: "Thank you" }).to_return(body: '{"id":"c2"}')
      post "#{base}/conversations/#{thread["id"]}/replies", params: { text: "Thank you", request_id: SecureRandom.uuid }, headers: headers, as: :json
      expect(response.parsed_body.dig("data", "outcome")).to eq("confirmed")
      expect(reply).to have_been_requested.once
      get "#{base}/conversations/#{thread["id"]}/messages", headers: headers
      expect(response.parsed_body.fetch("data").pluck("sender", "direction")).to eq([[nil, "outbound"], %w[Visitor inbound]])
    end

    it "backs off without dropping the mailbox when a comment read is refused" do
      put "#{base}/mailboxes/#{page.id}", params: { confirm_company: true, readers: [admin.id], responders: [] }, headers: headers, as: :json
      stub_request(:get, "#{graph}/#{page.external_id}/published_posts").with(query: hash_including({})).to_return(status: 403, body: "{}")
      CompanyInboxSyncJob.perform_now(CompanyMailbox.sole.id)
      expect(CompanyMailbox.sole.retry_at).to be_future
    end
  end

  describe "a member's own profile" do
    let(:member) { create(:workspace_membership, workspace: workspace) }
    let(:own) { auth_headers_for(member.user) }
    let!(:channel) do
      create(:social_account, workspace: workspace, user: member.user, platform_name: "youtube", account_type: "personal", name: "My channel")
    end

    before do
      channel.integration.update!(platform_settings: { "channel_id" => channel.external_id },
                                  scopes: CompanyMailbox::CHANNELS.dig("comments", "youtube").flatten)
    end

    it "is turned on by its owner and read by nobody else, admins included", :aggregate_failures do
      expect(cards("mine", as: own).sole).to include("state" => "ready", "personal" => true, "name" => "My channel")
      put "#{base}/mailboxes/#{channel.id}", headers: own, as: :json
      expect(response).to have_http_status(:no_content)
      box = CompanyMailbox.sole
      expect(box).to have_attributes(readers: [member.id], responders: [member.id])
      thread = box.company_conversations.create!(external_id: "c1", peer: "Comment c1", kind: "comments",
                                                 last_activity_at: Time.current, last_inbound_at: Time.current)

      get "#{base}/conversations", params: { scope: "mine" }, headers: own
      expect(response.parsed_body.fetch("data").pluck("id")).to eq([thread.id])
      get "#{base}/conversations", headers: own
      expect(response.parsed_body.fetch("data")).to be_empty

      expect(cards("mine")).to be_empty
      get "#{base}/conversations/#{thread.id}/messages", headers: headers
      expect(response).to have_http_status(:forbidden)
      expect(cards.pluck("account_id")).not_to include(channel.id)
    end

    it "offers a creator's own Instagram account for comments" do
      own_ig = create(:social_account, workspace: workspace, user: member.user, platform_name: "instagram", account_type: "personal")
      own_ig.integration.update!(scopes: %w[instagram_basic instagram_manage_comments instagram_manage_messages])
      card = cards("mine", as: own).find { |row| row["platform"] == "instagram" }
      expect(card).to include("state" => "ready", "channels" => ["comments"], "personal" => true)
    end

    it "cannot be turned on or removed by an admin" do
      put "#{base}/mailboxes/#{channel.id}", headers: headers, as: :json
      expect(response).to have_http_status(:forbidden)
      expect(CompanyMailbox.count).to eq(0)
    end

    it "survives a change of the workspace's company account on the same network" do
      put "#{base}/mailboxes/#{channel.id}", headers: own, as: :json
      Social::CompanyPages.new(workspace).choose!("youtube", nil)
      expect(CompanyMailbox.count).to eq(1)
    end
  end
end
