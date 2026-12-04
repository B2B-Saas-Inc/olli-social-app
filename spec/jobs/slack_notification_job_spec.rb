# frozen_string_literal: true

require "rails_helper"

RSpec.describe SlackNotificationJob do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:user) { create(:user) }
  let(:notification) do
    Notification.create!(workspace: workspace, user: user, notification_type: "content_published", title: "Published",
                         data: { link: "/calendar" })
  end

  before do
    allow(Rails.error).to receive(:report)
    allow(Rails.logger).to receive(:warn).and_call_original
    allow(Rails.logger).to receive(:error).and_call_original
    create(:integration, workspace: workspace, user: workspace.owner, platform: "slack", access_token: "xoxb-bot")
  end

  def stub_slack(method, path, body)
    stub_request(method, %r{slack\.com/api/#{Regexp.escape(path)}})
      .with(headers: { "Authorization" => "Bearer xoxb-bot" })
      .to_return(body: body.to_json, headers: { "Content-Type" => "application/json" })
  end

  def deliver
    described_class.perform_now(user.id, notification.id, workspace.id)
  end

  def stub_lookup(body = { ok: true, user: { id: "U7" } })
    stub_slack(:get, "users.lookupByEmail", body)
  end

  def stub_open(body = { ok: true, channel: { id: "D1" } })
    stub_slack(:post, "conversations.open", body)
  end

  def button_url(link)
    notification.update!(data: { link: link }.compact)
    stub_lookup
    stub_open
    sent = nil
    stub_slack(:post, "chat.postMessage", { ok: true }).with { |request| sent = JSON.parse(request.body) }

    deliver

    sent["blocks"].dig(1, "elements", 0, "url")
  end

  it "links to the notification's page in the workspace it belongs to" do
    stub_const("ENV", ENV.to_h.merge("FRONTEND_URL" => "https://app.test"))

    expect(button_url("/amplification/42")).to eq("https://app.test/amplification/42?workspace=#{workspace.id}")
  end

  it "keeps the query a link already has" do
    stub_const("ENV", ENV.to_h.merge("FRONTEND_URL" => "https://app.test"))

    expect(button_url("/settings?tab=team")).to eq("https://app.test/settings?tab=team&workspace=#{workspace.id}")
  end

  it "has no button for a notification without a link" do
    expect(button_url(nil)).to be_nil
  end

  it "sends the notification as a DM with the connection's bot token" do
    stub_lookup
    stub_open
    message = stub_slack(:post, "chat.postMessage", { ok: true })
              .with { |request| request.body.include?('"channel":"D1"') && request.body.include?("/calendar?workspace=#{workspace.id}\"") }

    deliver

    expect(message).to have_been_requested
    expect(Rails.error).not_to have_received(:report)
  end

  def expect_reported(message)
    expect(Rails.error).to have_received(:report).once.with(
      having_attributes(class: SlackNotificationJob::DeliveryError, message: message),
      handled: true,
      context: { user_id: user.id, workspace_id: workspace.id, notification_id: notification.id,
                 feature: "slack_notification" }
    )
    expect(Rails.logger).to have_received(:error).with(a_string_including(message, workspace.id.to_s))
    expect(described_class).not_to have_been_enqueued
  end

  it "reports a lookup the bot token has no scope for" do
    stub_lookup({ ok: false, error: "missing_scope", needed: "users:read.email" })

    deliver

    expect_reported("users.lookupByEmail failed: missing_scope (needs users:read.email)")
    expect(a_request(:post, /slack\.com/)).not_to have_been_made
  end

  it "only logs a member whose email is not in the Slack workspace" do
    stub_lookup({ ok: false, error: "users_not_found" })

    deliver

    expect(Rails.logger).to have_received(:warn).with(a_string_including("users_not_found", user.id.to_s))
    expect(Rails.logger).not_to have_received(:warn).with(a_string_including(user.email))
    expect(Rails.error).not_to have_received(:report)
    expect(a_request(:post, /slack\.com/)).not_to have_been_made
  end

  it "reports a DM that cannot be opened" do
    stub_lookup
    stub_open({ ok: false, error: "missing_scope", needed: "im:write" })

    deliver

    expect_reported("conversations.open failed: missing_scope (needs im:write)")
    expect(a_request(:post, /chat\.postMessage/)).not_to have_been_made
  end

  it "reports a message Slack refuses" do
    stub_lookup
    stub_open
    stub_slack(:post, "chat.postMessage", { ok: false, error: "invalid_blocks" })

    deliver

    expect_reported("chat.postMessage failed: invalid_blocks")
  end

  it "reports an answer that is not Slack's JSON" do
    stub_lookup
    stub_open
    stub_request(:post, /chat\.postMessage/)
      .to_return(status: 502, body: "<html>look again later</html>", headers: { "Content-Type" => "text/html" })

    deliver

    expect_reported("chat.postMessage failed: HTTP 502")
  end

  it "retries when Slack cannot be reached for the lookup" do
    stub_request(:get, /users\.lookupByEmail/).to_timeout

    deliver

    expect(described_class).to have_been_enqueued.with(user.id, notification.id, workspace.id)
  end
end
