# frozen_string_literal: true

require "rails_helper"

RSpec.describe SlackNotificationJob do
  let(:workspace) { create(:workspace) }
  let(:user) { create(:user) }
  let(:notification) do
    Notification.create!(workspace: workspace, user: user, notification_type: "content_published", title: "Published",
                         data: { link: "/calendar" })
  end

  before do
    create(:integration, workspace: workspace, user: workspace.owner, platform: "slack", access_token: "xoxb-bot")
  end

  def stub_slack(method, path, body)
    stub_request(method, %r{slack\.com/api/#{Regexp.escape(path)}})
      .with(headers: { "Authorization" => "Bearer xoxb-bot" })
      .to_return(body: body.to_json, headers: { "Content-Type" => "application/json" })
  end

  it "sends the notification as a DM with the connection's bot token" do
    stub_slack(:get, "users.lookupByEmail", { ok: true, user: { id: "U7" } })
    stub_slack(:post, "conversations.open", { ok: true, channel: { id: "D1" } })
    message = stub_slack(:post, "chat.postMessage", { ok: true })
              .with { |request| request.body.include?('"channel":"D1"') && request.body.include?('/calendar"') }

    described_class.perform_now(user.id, notification.id, workspace.id)

    expect(message).to have_been_requested
  end
end
