# frozen_string_literal: true

require "rails_helper"

# How Facebook and Instagram connections reach RequireReconnect.
RSpec.describe Social::RequireReconnect do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:dead_token) do
    { status: 400, body: { error: { message: "Error validating access token", type: "OAuthException", code: 190 } }.to_json }
  end

  def account_for(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
  end

  def publish(account, **attributes)
    event = create(:calendar_event, workspace: workspace, user: user, social_account: account,
                                    content: "Hello", status: :publishing, **attributes)
    Social::Publisher.new(event).call
    event.reload
  end

  def expect_reconnect_requested(account, network)
    expect(account.integration.reload.status).to eq("error")
    expect(Notification.where(title: "Reconnect #{network}").map(&:user)).to include(user)
  end

  context "with a Facebook Page" do
    let(:account) { account_for("facebook", account_type: "organization", external_id: "42", access_token: "page-token") }

    it "asks for a reconnect when Facebook no longer takes the token" do
      stub_request(:post, "https://graph.facebook.com/v27.0/42/feed").to_return(dead_token)

      event = publish(account)

      expect(event.publish_error).to include("Reconnect Facebook in Settings")
      expect_reconnect_requested(account, "Facebook")
      expect(Notification.where(title: "Reconnect Facebook").map(&:user)).to include(workspace.owner)
    end

    it "leaves the connection alone for any other refusal" do
      stub_request(:post, "https://graph.facebook.com/v27.0/42/feed")
        .to_return(status: 400, body: { error: { message: "Duplicate status", code: 506 } }.to_json)

      expect(publish(account).publish_error).to eq("Duplicate status (HTTP 400)")
      expect(account.integration.reload.status).to eq("active")
    end

    it "sends a mail in the network's name" do
      stub_request(:post, "https://graph.facebook.com/v27.0/42/feed").to_return(dead_token)
      publish(account)

      mail = ConnectionMailer.reconnect(user, account.integration.reload)

      expect(mail.subject).to include("Facebook")
      expect(mail.body.encoded).to include("Connect Facebook Pages")
    end
  end

  context "with an Instagram account" do
    let(:account) { account_for("instagram", external_id: "ig1") }
    let(:image) { { media_asset: image_asset(workspace, user) } }

    it "asks for a reconnect when publishing is refused" do
      stub_request(:post, "https://graph.instagram.com/v27.0/ig1/media").to_return(dead_token)

      expect(publish(account, **image).publish_error).to include("Reconnect Instagram in Settings")
      expect_reconnect_requested(account, "Instagram")
    end

    it "asks for a reconnect when the token refresh is refused" do
      account.integration.update!(token_expires_at: 3.days.from_now)
      stub_request(:get, %r{graph\.instagram\.com/refresh_access_token}).to_return(dead_token)

      expect { Instagram::TokenRefresher.call(account.integration) }.to raise_error(Instagram::ReconnectRequiredError)
      expect_reconnect_requested(account, "Instagram")
    end

    it "keeps the connection when the refresh fails for another reason" do
      account.integration.update!(token_expires_at: 3.days.from_now)
      stub_request(:get, %r{graph\.instagram\.com/refresh_access_token}).to_return(status: 500, body: "oops")

      expect(Instagram::TokenRefresher.call(account.integration)).to eq("token-instagram")
      expect(account.integration.reload.status).to eq("active")
    end

    it "marks lapsed connections from the daily job and still refreshes the rest" do
      account.integration.update!(token_expires_at: 1.day.ago)
      other = account_for("instagram", user: member_of(workspace), external_id: "ig2")
      other.integration.update!(token_expires_at: 3.days.from_now)
      stub_request(:get, %r{graph\.instagram\.com/refresh_access_token})
        .to_return(body: { access_token: "fresh", expires_in: 5_184_000 }.to_json)

      Recurring::RefreshInstagramTokensJob.perform_now

      expect_reconnect_requested(account, "Instagram")
      expect(other.integration.reload.access_token).to eq("fresh")
    end
  end
end
