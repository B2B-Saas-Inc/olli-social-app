# frozen_string_literal: true

require "rails_helper"

RSpec.describe Linkedin::SyncService do
  let(:token_url) { Linkedin::OAuthService::TOKEN_URL }
  let(:settings) { {} }
  let(:integration) { create(:integration, platform_settings: settings) }

  before do
    stub_const("ENV", ENV.to_h.merge(
                        "LINKEDIN_CLIENT_ID" => "client-id",
                        "LINKEDIN_CLIENT_SECRET" => "client-secret",
                        "LINKEDIN_REDIRECT_URI" => "https://app.example.test/callback"
                      ))
    allow(Rails.error).to receive(:report).and_call_original
  end

  def expect_one_report(error_class, **context)
    expect(Rails.error).to have_received(:report).with(
      an_instance_of(error_class),
      handled: true,
      context: hash_including(
        user_id: integration.user_id,
        workspace_id: integration.workspace_id,
        integration_id: integration.id,
        feature: "linkedin_sync",
        **context
      )
    ).once
  end

  context "when LinkedIn answers 400 invalid_grant to the token refresh" do
    let(:integration) do
      create(:integration, platform_settings: settings, token_expires_at: 1.minute.ago,
                           access_token: "stale", refresh_token: "revoked",
                           scopes: [Linkedin::PostService::MEMBER_READ_SCOPE])
    end

    before { stub_request(:post, token_url).to_return(status: 400, body: { error: "invalid_grant" }.to_json) }

    context "with only a profile to sync" do
      let(:settings) { { "linkedin_user_id" => "abc123" } }

      it "reports the failed profile sync once" do
        described_class.new(integration).sync!

        expect(Rails.error).to have_received(:report).once
        expect_one_report(Linkedin::ReconnectRequiredError, sync_stage: "profile")
      end
    end

    context "with only a company page to sync" do
      let(:settings) { { "selected_organization_id" => "org456" } }

      it "reports the failed organization sync once" do
        described_class.new(integration).sync!

        expect(Rails.error).to have_received(:report).once
        expect_one_report(Linkedin::ReconnectRequiredError, sync_stage: "organization", organization_id: "org456")
      end
    end

    context "with both a profile and a company page" do
      let(:settings) { { "linkedin_user_id" => "abc123", "selected_organization_id" => "org456" } }

      it "reports each failure once and still records the run" do
        described_class.new(integration).sync!

        expect(Rails.error).to have_received(:report).twice
        expect_one_report(Linkedin::ReconnectRequiredError, sync_stage: "profile")
        expect_one_report(Linkedin::ReconnectRequiredError, sync_stage: "organization")
        expect(integration.reload.last_sync_at).to be_present
      end
    end
  end

  context "when saving imported posts fails" do
    let(:post_service) { instance_double(Linkedin::PostService, fetch_user_posts: posts) }
    let(:posts) do
      (1..7).map { |n| { id: "urn:li:share:#{n}", text: "Post #{n}", lifecycle_state: "PUBLISHED" } }
    end

    # The same association proxy the service reads, so its lookups can be failed.
    let(:calendar_events) { integration.workspace.calendar_events }

    before do
      allow(Linkedin::PostService).to receive(:new).with(integration).and_return(post_service)
    end

    it "sends one report for posts that fail for the same reason" do
      allow(calendar_events).to receive(:find_or_initialize_by).and_raise(ActiveRecord::StatementInvalid, "boom")

      described_class.new(integration).sync!

      expect(Rails.error).to have_received(:report).once
      expect_one_report(ActiveRecord::StatementInvalid,
                        sync_stage: "post",
                        failed_posts: 7,
                        post_ids: posts.first(5).pluck(:id))
    end

    it "sends a separate report for each kind of error" do
      errors = [ActiveRecord::StatementInvalid.new("boom"), ArgumentError.new("bad value")].cycle
      allow(calendar_events).to receive(:find_or_initialize_by) { raise errors.next }

      described_class.new(integration).sync!

      expect(Rails.error).to have_received(:report).twice
      expect_one_report(ActiveRecord::StatementInvalid, sync_stage: "post", failed_posts: 4)
      expect_one_report(ArgumentError, sync_stage: "post", failed_posts: 3)
    end

    it "reports nothing when every post saves" do
      described_class.new(integration).sync!

      expect(Rails.error).not_to have_received(:report)
      expect(integration.workspace.calendar_events.count).to eq(7)
    end
  end

  describe "company page posts" do
    let(:workspace) { integration.workspace }
    let(:settings) { { "selected_organization_id" => "200" } }
    let(:post_service) { instance_double(Linkedin::PostService, fetch_user_posts: []) }
    let!(:chosen) { page_account("200") }
    let!(:old_page) { page_account("100") }

    def page_account(external_id)
      create(:social_account, workspace: workspace, user: integration.user, integration: integration,
                              account_type: "organization", external_id: external_id)
    end

    def page_post(id, text: "Post #{id}", posted_at: 2.days.ago)
      { id: "urn:li:share:#{id}", text: text, created_at: posted_at, lifecycle_state: "PUBLISHED" }
    end

    include ActiveSupport::Testing::TimeHelpers

    # posted_at: when it went out on LinkedIn; the row is saved at the current time.
    def linkedin_event(id, posted_at: 3.days.ago, **attributes)
      create(:calendar_event, workspace: workspace, user: integration.user, integration: integration,
                              platform: "linkedin", status: :published, author_type: "organization",
                              content: "Post #{id}", linkedin_post_id: "urn:li:share:#{id}",
                              scheduled_for: posted_at, **attributes)
    end

    def page_posts(*posts)
      allow(post_service).to receive(:fetch_organization_posts).and_return(posts)
    end

    before do
      allow(Linkedin::PostService).to receive(:new).with(integration).and_return(post_service)
      page_posts(page_post(1))
    end

    it "records the chosen page on each imported post and shows mentions as names" do
      page_posts(page_post(1, text: "@[Haus](urn:li:organization:87085940) hired a CRO"))

      described_class.new(integration).sync!

      event = workspace.calendar_events.find_by!(linkedin_post_id: "urn:li:share:1")
      expect(event).to have_attributes(social_account: chosen, content: "Haus hired a CRO", title: "Haus hired a CRO")
      expect(event).to be_imported
    end

    it "removes posts imported from a page the workspace no longer uses" do
      old = linkedin_event(9, social_account: old_page, imported_at: 1.day.ago)

      described_class.new(integration).sync!

      expect(CalendarEvent.exists?(old.id)).to be(false)
      expect(workspace.calendar_events.where(social_account: chosen).count).to eq(1)
    end

    it "keeps posts published through Olli, whichever page they went to" do
      published = linkedin_event(9, social_account: old_page, external_post_id: "urn:li:share:9")

      described_class.new(integration).sync!

      expect(CalendarEvent.exists?(published.id)).to be(true)
    end

    it "does not overwrite a post published through Olli when LinkedIn returns it" do
      published = linkedin_event(1, social_account: chosen, external_post_id: "urn:li:share:1", content: "As written")

      described_class.new(integration).sync!

      expect(published.reload).to have_attributes(content: "As written", imported_at: nil)
    end

    context "with posts imported before imports were marked" do
      it "claims those in the chosen page's history and removes the rest" do
        page_posts(page_post(1), page_post(2))
        posted_at = 3.days.ago
        own = travel_to(1.day.ago) { linkedin_event(2, posted_at:) }
        other = travel_to(1.day.ago) { linkedin_event(7, posted_at:) }

        described_class.new(integration).sync!

        expect(own.reload).to have_attributes(social_account_id: chosen.id)
        expect(own).to be_imported
        expect(CalendarEvent.exists?(other.id)).to be(false)
      end

      it "leaves a post written in Olli before it went out" do
        posted_at = 3.days.ago
        written = travel_to(5.days.ago) { linkedin_event(7, posted_at:) }

        described_class.new(integration).sync!

        expect(CalendarEvent.exists?(written.id)).to be(true)
      end

      it "removes nothing unmarked when the page's history cannot be read" do
        allow(post_service).to receive(:fetch_organization_posts).and_raise(Faraday::ServerError, "down")
        posted_at = 3.days.ago
        other = travel_to(1.day.ago) { linkedin_event(7, posted_at:) }

        described_class.new(integration).sync!

        expect(CalendarEvent.exists?(other.id)).to be(true)
      end
    end

    context "when the workspace has no company page" do
      let(:settings) { {} }

      it "removes every imported company page post" do
        old = linkedin_event(9, social_account: old_page, imported_at: 1.day.ago)

        described_class.new(integration).sync!

        expect(CalendarEvent.exists?(old.id)).to be(false)
      end
    end
  end
end
