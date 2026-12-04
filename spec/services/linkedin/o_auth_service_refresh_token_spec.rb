# frozen_string_literal: true

require "rails_helper"

RSpec.describe Linkedin::OAuthService, "#refresh_token" do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:integration) { linkedin_connection(workspace) }
  let(:profile_url) { "https://api.linkedin.com/v2/me" }

  before do
    stub_linkedin_env
    fresh_linkedin_breaker
  end

  def call_linkedin(connection = integration)
    Linkedin::ApiClient.new(connection).get("/v2/me")
  end

  def reconnect_notices
    Notification.where(title: Linkedin::ReconnectNotice::TITLE)
  end

  shared_examples "a connection that must be reconnected" do
    it "marks it, tells the owner by notification and email, and says why the call failed" do
      expect { call_linkedin }
        .to raise_error(Linkedin::ReconnectRequiredError, /Reconnect LinkedIn in Settings/)
        .and have_enqueued_mail(ConnectionMailer, :linkedin_reconnect).with(workspace.owner, integration)

      expect(integration.reload).to be_status_error
      expect(reconnect_notices.pluck(:user_id)).to eq([workspace.owner.id])
    end
  end

  describe "when LinkedIn says the refresh token is dead" do
    before { stub_linkedin_refresh }

    it_behaves_like "a connection that must be reconnected"

    it "asks LinkedIn once and tells the owner once, however often it is called" do
      expect do
        3.times { expect { call_linkedin }.to raise_error(Linkedin::ReconnectRequiredError) }
      end.to have_enqueued_mail(ConnectionMailer, :linkedin_reconnect).once

      expect(a_request(:post, LinkedinHelpers::LINKEDIN_TOKEN_URL)).to have_been_made.once
      expect(reconnect_notices.count).to eq(1)
    end

    it "tells the owner once when two jobs loaded the connection before either was refused" do
      copies = Array.new(2) { Integration.find(integration.id) }

      expect do
        copies.each { |copy| expect { call_linkedin(copy) }.to raise_error(Linkedin::ReconnectRequiredError) }
      end.to have_enqueued_mail(ConnectionMailer, :linkedin_reconnect).once

      expect(reconnect_notices.count).to eq(1)
    end

    it "leaves a connection alone that was reconnected after this job loaded it" do
      stale = Integration.find(integration.id)
      Integration.find(integration.id).update!(access_token: "new-access", refresh_token: "new-refresh",
                                               token_expires_at: 60.days.from_now)

      expect { call_linkedin(stale) }.to raise_error(Faraday::BadRequestError)

      expect(integration.reload).to be_status_active
      expect(reconnect_notices).to be_empty
    end

    it "tells them again if a reconnected account is refused later" do
      expect { call_linkedin }.to raise_error(Linkedin::ReconnectRequiredError)
      integration.reload.update!(status: :active, refresh_token: "another", token_expires_at: 1.minute.ago)

      expect { call_linkedin(Integration.find(integration.id)) }.to raise_error(Linkedin::ReconnectRequiredError)

      expect(reconnect_notices.count).to eq(2)
    end

    it "is found when LinkedIn refuses an access token that had not expired" do
      integration.update!(token_expires_at: 30.days.from_now)
      stub_request(:get, profile_url).to_return(status: 401)

      expect { call_linkedin }.to raise_error(Linkedin::ReconnectRequiredError)

      expect(integration.reload).to be_status_error
    end
  end

  describe "when LinkedIn answers invalid_grant" do
    before { stub_linkedin_refresh(body: { error: "invalid_grant" }) }

    it_behaves_like "a connection that must be reconnected"
  end

  describe "failures that say nothing about this connection" do
    {
      "a wrong client secret" => [401, { error: "invalid_client", error_description: "Client authentication failed" }],
      "a wrong client id" => [400, { error: "invalid_client_id", error_description: "The client_id is invalid" }],
      "a missing parameter" => [400, { error: "invalid_request",
                                       error_description: 'A required parameter "refresh_token" is missing' }],
      "an unrecognised refusal" => [400, { error: "something_new" }],
      "a dead-token description on a server error" => [500, LinkedinHelpers::DEAD_REFRESH_TOKEN_ANSWER],
      "rate limiting" => [429, {}],
      "an outage" => [503, "<html>Service unavailable</html>"],
      "a body that is not an object" => [400, "[]"]
    }.each do |name, (status, body)|
      it "changes nothing and reports #{name}", :aggregate_failures do
        stub_linkedin_refresh(status: status, body: body)
        allow(Rails.error).to receive(:report).and_call_original

        expect { call_linkedin }.to raise_error(Faraday::Error)

        expect(integration.reload).to be_status_active
        expect(reconnect_notices).to be_empty
        expect(enqueued_jobs).to be_empty
        expect(a_request(:post, LinkedinHelpers::LINKEDIN_TOKEN_URL)).to have_been_made.once
        expect(Rails.error).to have_received(:report).with(
          kind_of(Faraday::Error), handled: true,
                                   context: hash_including(linkedin_status: status, user_id: workspace.owner.id,
                                                           integration_id: integration.id,
                                                           feature: "linkedin_token_refresh")
        )
      end
    end

    it "changes nothing when LinkedIn does not answer" do
      stub_request(:post, LinkedinHelpers::LINKEDIN_TOKEN_URL).to_timeout

      expect { call_linkedin }.to raise_error(Faraday::ConnectionFailed)

      expect(integration.reload).to be_status_active
    end

    it "reports what LinkedIn said without any credential" do
      stub_linkedin_refresh(body: { error: "something_new", error_description: "Try later" })
      context = nil
      allow(Rails.error).to receive(:report) { |_error, **options| context = options[:context] }

      expect { call_linkedin }.to raise_error(Faraday::BadRequestError)

      expect(context).to include(linkedin_error: "something_new", linkedin_error_description: "Try later")
      expect(context.to_s).not_to include("access-secret", "refresh-secret", "client-secret")
    end
  end

  describe "a connection with no refresh token" do
    let(:integration) { linkedin_connection(workspace, refresh_token: nil, token_expires_at: expires_at) }

    context "with an access token that is about to expire" do
      let(:expires_at) { 2.minutes.from_now }

      it "uses what is left of it" do
        stub_request(:get, profile_url).to_return(body: { id: "1" }.to_json)

        expect(call_linkedin).to eq("id" => "1")
        expect(integration.reload).to be_status_active
        expect(a_request(:post, LinkedinHelpers::LINKEDIN_TOKEN_URL)).not_to have_been_made
      end

      it "must be reconnected once LinkedIn refuses it" do
        stub_request(:get, profile_url).to_return(status: 401)

        expect { call_linkedin }.to raise_error(Linkedin::ReconnectRequiredError)

        expect(integration.reload).to be_status_error
        expect(a_request(:post, LinkedinHelpers::LINKEDIN_TOKEN_URL)).not_to have_been_made
      end
    end

    context "with an expired access token" do
      let(:expires_at) { 1.minute.ago }

      it_behaves_like "a connection that must be reconnected"

      it "does not send LinkedIn an empty refresh token" do
        expect { call_linkedin }.to raise_error(Linkedin::ReconnectRequiredError)

        expect(a_request(:post, LinkedinHelpers::LINKEDIN_TOKEN_URL)).not_to have_been_made
      end
    end
  end

  it "still refreshes a good token and makes the call" do
    stub_linkedin_refresh(status: 200, body: { access_token: "fresh", expires_in: 5_184_000 })
    call = stub_request(:get, profile_url).with(headers: { "Authorization" => "Bearer fresh" })
                                          .to_return(body: { id: "1" }.to_json)

    expect(call_linkedin).to eq("id" => "1")

    expect(call).to have_been_made
    expect(integration.reload).to have_attributes(status: "active", access_token: "fresh",
                                                  refresh_token: "refresh-secret")
  end
end
