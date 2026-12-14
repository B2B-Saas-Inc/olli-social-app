# frozen_string_literal: true

require "rails_helper"

RSpec.describe CalendarReminderJob do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let!(:event) { create(:calendar_event, workspace: workspace, user: user, title: "Launch", scheduled_for: 1.hour.from_now) }

  before { allow(BroadcastService).to receive(:broadcast_notification) }

  def reminders
    workspace.notifications.where(notification_type: "calendar_reminder", user: user)
  end

  it "is scheduled every 5 minutes in production" do
    schedule = YAML.load_file(Rails.root.join("config/recurring.yml"), aliases: true).dig("production", "calendar_reminders")

    expect(schedule).to include("class" => "CalendarReminderJob", "schedule" => "every 5 minutes")
  end

  it "reminds the person who scheduled the post once, though two runs see it" do
    described_class.perform_now
    travel(5.minutes) { described_class.perform_now }

    expect(reminders.count).to eq(1)
    expect(reminders.first).to have_attributes(title: "Your post goes out in about an hour",
                                               body: "'Launch' is scheduled for LinkedIn in about an hour.")
    expect(reminders.first.data).to include("link" => "/calendar/#{event.id}", "calendar_event_id" => event.id)
  end

  it "reminds again after the post is moved to a new time" do
    described_class.perform_now
    event.update!(scheduled_for: 3.hours.from_now)
    travel(2.hours) { described_class.perform_now }

    expect(reminders.count).to eq(2)
  end

  it "skips posts outside the hour window and posts no longer scheduled" do
    create(:calendar_event, workspace: workspace, user: user, scheduled_for: 3.hours.from_now)
    create(:calendar_event, workspace: workspace, user: user, scheduled_for: 1.hour.from_now, status: :published)

    described_class.perform_now

    expect(reminders.pluck(:data).pluck("calendar_event_id")).to eq([event.id])
  end

  context "with calendar reminder emails switched on" do
    include_context "with PostHog email delivery"

    before { NotificationPreference.for(user, workspace).update_preferences("calendar" => { "email" => true }) }

    it "emails the reminder through PostHog" do
      perform_enqueued_jobs(only: NotificationEmailJob) { described_class.perform_now }

      expect(posthog_emails.size).to eq(1)
      expect(posthog_emails.first).to include("to" => user.email, "template_key" => "notification-calendar_reminder")
    end
  end
end
