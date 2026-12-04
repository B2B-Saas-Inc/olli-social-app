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
end
