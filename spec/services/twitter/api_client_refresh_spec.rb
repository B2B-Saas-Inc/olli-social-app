# frozen_string_literal: true

require "rails_helper"

RSpec.describe Twitter::ApiClient, :x_on_plan do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:integration) { twitter_connection(workspace, user: user) }
  let(:tweets_url) { "https://api.x.com/2/tweets" }
  let(:token_url) { TwitterHelpers::TWITTER_TOKEN_URL }

  before { stub_twitter_env }

  def call_x(connection = integration)
    described_class.new(connection).post("tweets", body: { text: "Hello" })
  end

  def reconnect_notices
    Notification.where(title: "Reconnect X")
  end

  def stub_tweet(status: 201, body: { data: { id: "55" } })
    stub_request(:post, tweets_url).to_return(status: status, body: body.to_json)
  end

  def stub_good_refresh
    stub_twitter_refresh(status: 200, body: { access_token: "new-access", refresh_token: "new-refresh", expires_in: 7200 })
  end

  def publish(connection = integration)
    event = create(:calendar_event, workspace: workspace, user: user, platform: "twitter",
                                    social_account: connection.social_accounts.first, content: "Hello",
                                    status: :publishing)
    Social::Publisher.new(event).call
    event.reload
  end

  it "keeps the rotated refresh token and sends the request with the new access token" do
    stub_good_refresh
    tweet = stub_tweet.with(headers: { "Authorization" => "Bearer new-access" })

    call_x

    expect(tweet).to have_been_requested
    expect(integration.reload).to have_attributes(status: "active", refresh_token: "new-refresh")
  end

  shared_examples "a connection that must be reconnected" do
    it "marks it, tells the owner by notification and email, and says why the call failed" do
      expect { call_x }
        .to raise_error(Twitter::ReconnectRequiredError, /Reconnect X in Settings/)
        .and have_enqueued_mail(ConnectionMailer, :reconnect).with(user, integration)

      expect(integration.reload).to be_status_error
      expect(reconnect_notices.pluck(:user_id)).to eq([user.id])
    end
  end

  describe "when X says the refresh token is dead" do
    before { stub_twitter_refresh }

    it_behaves_like "a connection that must be reconnected"

    # Truncation, so that a mark rolled back with the refresh lock would show.
    it "keeps the mark once the refresh lock is released", :truncation do
      expect { call_x }.to raise_error(Twitter::ReconnectRequiredError)

      expect(Integration.find(integration.id)).to be_status_error
    end

    it "asks X once and tells the owner once, however often it is called" do
      expect do
        3.times { expect { call_x }.to raise_error(Twitter::ReconnectRequiredError) }
      end.to have_enqueued_mail(ConnectionMailer, :reconnect).once

      expect(a_request(:post, token_url)).to have_been_made.once
      expect(reconnect_notices.count).to eq(1)
    end

    it "asks X once when two jobs loaded the connection before either was refused" do
      copies = Array.new(2) { Integration.find(integration.id) }

      expect do
        copies.each { |copy| expect { call_x(copy) }.to raise_error(Twitter::ReconnectRequiredError) }
      end.to have_enqueued_mail(ConnectionMailer, :reconnect).once

      expect(a_request(:post, token_url)).to have_been_made.once
    end

    it "leaves alone a connection that was renewed before it could be marked" do
      allow(Social::RequireReconnect).to receive(:call).and_wrap_original do |original, connection, **options|
        Integration.find(connection.id).update!(refresh_token: "renewed")
        original.call(connection, **options)
      end

      expect { call_x }.to raise_error(Faraday::BadRequestError)

      expect(integration.reload).to be_status_active
      expect(reconnect_notices).to be_empty
    end

    it "tells the author to reconnect on the failed post" do
      event = publish

      expect(event).to have_attributes(status: "failed", publish_error: Twitter::ReconnectRequiredError.new.message)
      expect(Notification.where(user: user).pluck(:notification_type))
        .to contain_exactly("system_announcement", "content_failed")
    end

    it "does not ask X again for the next post" do
      publish

      expect(publish.publish_error).to include("is disconnected. Reconnect it")
      expect(a_request(:post, token_url)).to have_been_made.once
    end

    it "does not send the post" do
      expect { call_x }.to raise_error(Twitter::ReconnectRequiredError)

      expect(a_request(:post, tweets_url)).not_to have_been_made
    end
  end

  describe "when X answers invalid_grant" do
    before { stub_twitter_refresh(body: { error: "invalid_grant" }) }

    it_behaves_like "a connection that must be reconnected"
  end

  describe "when X refuses an access token that has not expired, then the refresh" do
    before do
      integration.update!(token_expires_at: 1.hour.from_now)
      stub_tweet(status: 401, body: {})
      stub_twitter_refresh
    end

    it_behaves_like "a connection that must be reconnected"
  end

  it "refreshes once and retries once when X refuses an access token" do
    integration.update!(token_expires_at: 1.hour.from_now)
    stub_good_refresh
    stub_tweet(status: 401, body: {})

    expect { call_x }.to raise_error(Faraday::UnauthorizedError)

    expect(a_request(:post, token_url)).to have_been_made.once
    expect(a_request(:post, tweets_url)).to have_been_made.twice
    expect(integration.reload).to be_status_active
  end

  describe "failures that say nothing about the connection" do
    {
      "a wrong app client id" =>
        [400, { error: "invalid_client", error_description: "Value passed for the client id was invalid." }],
      "refused app credentials" =>
        [401, { error: "unauthorized_client", error_description: "Missing valid authorization header" }],
      "an unauthorized client" => [400, { error: "unauthorized_client" }],
      "a missing request parameter" =>
        [400, { error: "invalid_request", error_description: "Missing required parameter [client_id]." }],
      "the dead token wording under another status" => [403, TwitterHelpers::DEAD_REFRESH_TOKEN_ANSWER],
      "a rate limit" => [429, { title: "Too Many Requests" }],
      "an outage" => [503, "<html>Service Unavailable</html>"],
      "an answer that is not an object" => [400, "[]"]
    }.each do |name, (status, body)|
      it "changes nothing and reports #{name}", :aggregate_failures do
        stub_twitter_refresh(status: status, body: body)
        allow(Rails.error).to receive(:report).and_call_original

        expect { call_x }.to raise_error(Faraday::Error)

        expect(a_request(:post, token_url)).to have_been_made.once
        expect(integration.reload).to be_status_active
        expect(reconnect_notices).to be_empty
        expect(Rails.error).to have_received(:report).with(
          kind_of(Faraday::Error), handled: true,
                                   context: hash_including(x_status: status, user_id: user.id, feature: "x_token_refresh")
        )
      end
    end

    it "changes nothing after a timeout" do
      stub_request(:post, token_url).to_timeout

      expect { call_x }.to raise_error(Faraday::ConnectionFailed)

      expect(integration.reload).to be_status_active
    end

    it "reports what X said without any credential" do
      stub_twitter_refresh(body: { error: "something_new", error_description: "Try later" })
      context = nil
      allow(Rails.error).to receive(:report) { |_error, **options| context = options[:context] }

      expect { call_x }.to raise_error(Faraday::BadRequestError)

      expect(context).to include(x_error: "something_new", x_error_description: "Try later")
      expect(context.to_s).not_to include("access-secret", "refresh-secret", "client-secret")
    end
  end

  describe "without a refresh token" do
    before { integration.update!(refresh_token: nil) }

    context "with an access token that is about to expire" do
      before { integration.update!(token_expires_at: 1.minute.from_now) }

      it "uses what is left of it" do
        stub_tweet

        call_x

        expect(a_request(:post, token_url)).not_to have_been_made
        expect(integration.reload).to be_status_active
      end

      it "asks for a reconnect once X refuses it" do
        stub_tweet(status: 401, body: {})

        expect { call_x }.to raise_error(Twitter::ReconnectRequiredError)

        expect(a_request(:post, token_url)).not_to have_been_made
        expect(integration.reload).to be_status_error
      end
    end

    context "with an expired access token" do
      it "asks for a reconnect without calling X" do
        expect { call_x }.to raise_error(Twitter::ReconnectRequiredError)

        expect(a_request(:any, /api\.x\.com/)).not_to have_been_made
        expect(integration.reload).to be_status_error
      end
    end
  end
end
