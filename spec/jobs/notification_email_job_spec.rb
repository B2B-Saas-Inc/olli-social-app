# frozen_string_literal: true

require "rails_helper"

RSpec.describe NotificationEmailJob do
  include_context "with PostHog email delivery"

  let(:user) { create(:user, display_name: "Ana") }
  let(:workspace) { create(:workspace, owner: user) }

  def notification(type, **attrs)
    workspace.notifications.create!(
      user: user, notification_type: type, title: attrs.fetch(:title, "Your post goes out in about an hour"),
      body: attrs.fetch(:body, "'Launch' is scheduled for LinkedIn in about an hour."),
      data: attrs.fetch(:data, { "link" => "/calendar/abc" })
    )
  end

  def set_email(category, enabled)
    NotificationPreference.for(user, workspace).update_preferences(category => { "email" => enabled })
  end

  context "with calendar reminder emails switched on" do
    before { set_email("calendar", true) }

    it "sends the reminder through PostHog's transactional email API in the Olli Social layout" do
      described_class.perform_now(notification("calendar_reminder").id)

      expect(posthog_emails.size).to eq(1)
      email = posthog_emails.first
      expect(email).to include(
        "to" => user.email, "subject" => "Your post goes out in about an hour",
        "template_key" => "notification-calendar_reminder", "distinct_id" => user.id.to_s
      )
      expect(email["html"]).to include("olli-social-logo-light.png", "max-width:600px", "Hi Ana,",
                                       "Launch&#39; is scheduled for LinkedIn", "/calendar/abc")
      expect(email["text"]).to include("'Launch' is scheduled for LinkedIn",
                                       "You can change which notifications you get in your workspace settings.")
    end

    it "checks the preference when it sends, not only when it was queued" do
      id = notification("calendar_reminder").id
      set_email("calendar", false)

      described_class.perform_now(id)

      expect(posthog_emails).to be_empty
    end
  end

  it "sends nothing when calendar emails are off, as they are by default" do
    described_class.perform_now(notification("calendar_reminder").id)

    expect(posthog_emails).to be_empty
    expect(NotificationPreference.where(user: user)).to be_empty
  end

  it "sends a campaign assignment by default" do
    described_class.perform_now(notification("campaign_assigned", title: "You have been assigned").id)

    expect(posthog_emails.pluck("template_key")).to eq(["notification-campaign_assigned"])
  end

  it "sends system emails only to people who switched them on" do
    failed = notification("automation_failed", title: "An automation failed")
    described_class.perform_now(failed.id)
    expect(posthog_emails).to be_empty

    set_email("system", true)
    described_class.perform_now(failed.id)
    expect(posthog_emails.size).to eq(1)
  end

  it "never emails types that have their own email" do
    set_email("system", true)

    described_class.perform_now(notification("billing_alert", title: "Payment failed").id)

    expect(posthog_emails).to be_empty
  end

  it "sends nothing to someone no longer active in the workspace" do
    id = notification("campaign_assigned").id
    workspace.workspace_memberships.find_by!(user: user).update!(status: :inactive)

    described_class.perform_now(id)

    expect(posthog_emails).to be_empty
  end

  it "does nothing for a deleted notification" do
    expect { described_class.perform_now(SecureRandom.uuid) }.not_to raise_error
    expect(posthog_emails).to be_empty
  end

  it "sends an amplification request with its own email" do
    post = AmplificationPost.new(platform: "linkedin", post_url: "https://www.linkedin.com/feed/update/1",
                                 content_preview: "Our Q4 launch", target_audience: "Marketing leaders")
    allow(AmplificationPost).to receive(:find_by).with(id: "post-1").and_return(post)

    described_class.perform_now(
      notification("amplification_request", title: "New amplification request",
                                            data: { "amplification_post_id" => "post-1" }).id
    )

    expect(posthog_emails.first).to include("template_key" => "amplification-amplification_request")
    expect(posthog_emails.first["html"]).to include("https://www.linkedin.com/feed/update/1")
  end
end
