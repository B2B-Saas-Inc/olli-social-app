# frozen_string_literal: true

require "rails_helper"

RSpec.describe NotificationOrchestratorService do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }

  before { allow(BroadcastService).to receive(:broadcast_notification) }

  def notify(type)
    NotificationService.new(workspace: workspace).notify(user: user, title: "Hello", notification_type: type, link: "/calendar")
  end

  it "queues the email when the category's email switch is on" do
    NotificationPreference.for(user, workspace).update_preferences("calendar" => { "email" => true })

    notification = notify("calendar_reminder")

    expect(NotificationEmailJob).to have_been_enqueued.with(notification.id)
  end

  it "queues nothing when the switch is off" do
    notify("calendar_reminder")

    expect(NotificationEmailJob).not_to have_been_enqueued
  end

  it "queues nothing for a type with no email" do
    NotificationPreference.for(user, workspace).update_preferences("system" => { "email" => true })

    notify("system_announcement")

    expect(NotificationEmailJob).not_to have_been_enqueued
  end

  it "skips the in-app push when in-app is off" do
    NotificationPreference.for(user, workspace).update_preferences("calendar" => { "in_app" => false })

    notify("calendar_reminder")

    expect(BroadcastService).not_to have_received(:broadcast_notification)
  end

  it "follows the default for a channel the stored row never set" do
    NotificationPreference.for(user, workspace).update_column(:preferences, {})

    notify("calendar_reminder")
    notify("campaign_assigned")

    expect(NotificationEmailJob).to have_been_enqueued.once
  end
end
