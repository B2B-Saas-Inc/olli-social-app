# frozen_string_literal: true

require "rails_helper"

# Covers the import of a member's own posts, through the sync and mentions.
RSpec.describe Linkedin::PostService, "#fetch_user_posts" do
  let(:scopes) { %w[r_basicprofile w_member_social r_organization_social] }
  let(:settings) { { "linkedin_user_id" => "abc_12-3" } }
  let(:integration) do
    create(:integration, platform_settings: settings, scopes: scopes,
                         access_token: "token", token_expires_at: 30.days.from_now)
  end

  let(:member_url) { author_posts_url("urn:li:person:abc_12-3") }
  let(:member_post) do
    { id: "urn:li:share:1", author: "urn:li:person:abc_12-3", commentary: "From my profile",
      createdAt: 1_760_000_000_000, lifecycleState: "PUBLISHED", visibility: "PUBLIC" }
  end

  # LinkedIn's "Find Posts by Authors" request.
  def author_posts_url(urn)
    "https://api.linkedin.com/rest/posts?" \
      "author=#{ERB::Util.url_encode(urn)}&count=50&q=author&sortBy=LAST_MODIFIED&start=0"
  end

  before do
    allow(Rails.application.config.circuit_breakers[:linkedin]).to receive(:call).and_yield
    allow(Rails.error).to receive(:report).and_call_original
  end

  context "without r_member_social" do
    it "returns no posts and does not call LinkedIn" do
      expect(described_class.new(integration).fetch_user_posts).to eq([])

      expect(a_request(:any, /linkedin\.com/)).not_to have_been_made
    end

    it "treats a connection with no recorded permissions the same way" do
      integration.update!(scopes: nil)

      expect(described_class.new(integration).fetch_user_posts).to eq([])

      expect(a_request(:any, /linkedin\.com/)).not_to have_been_made
    end

    it "syncs the company page and reports no error" do
      integration.update!(platform_settings: settings.merge("selected_organization_id" => "456"))
      stub_request(:get, author_posts_url("urn:li:organization:456")).to_return(
        body: { elements: [member_post.merge(id: "urn:li:share:2", author: "urn:li:organization:456")] }.to_json
      )

      Linkedin::SyncService.new(integration).sync!

      expect(a_request(:get, member_url)).not_to have_been_made
      expect(integration.workspace.calendar_events.pluck(:linkedin_post_id, :author_type))
        .to eq([["urn:li:share:2", "organization"]])
      expect(Rails.error).not_to have_received(:report)
      expect(integration.reload.last_sync_at).to be_present
    end

    it "lists no mentions on the member's own posts" do
      expect(Linkedin::MentionsService.new(integration).fetch_mentions).to eq([])
    end

    it "is what every new connection gets" do
      expect(Linkedin::OAuthService::SCOPES.split).not_to include(described_class::MEMBER_READ_SCOPE)
    end
  end

  context "with r_member_social" do
    let(:scopes) { %w[r_basicprofile r_member_social] }

    it "imports the member's posts" do
      stub_request(:get, member_url).to_return(body: { elements: [member_post] }.to_json)

      Linkedin::SyncService.new(integration).sync!

      expect(integration.workspace.calendar_events.pluck(:linkedin_post_id, :author_type, :content))
        .to eq([["urn:li:share:1", "personal", "From my profile"]])
    end

    it "still reports a request LinkedIn refuses" do
      stub_request(:get, member_url).to_return(status: 400)

      Linkedin::SyncService.new(integration).sync!

      expect(Rails.error).to have_received(:report).with(
        an_instance_of(Faraday::BadRequestError),
        handled: true, context: hash_including(sync_stage: "profile")
      )
    end
  end
end
