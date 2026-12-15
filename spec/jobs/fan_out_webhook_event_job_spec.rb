# frozen_string_literal: true

require "rails_helper"

RSpec.describe FanOutWebhookEventJob do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:account) { create(:social_account, workspace: workspace, user: user) }
  let(:draft) { create(:draft, workspace: workspace, user: user) }
  let(:calendar_event) do
    create(:calendar_event, workspace: workspace, user: user, social_account: account, draft: draft, status: :published, content: "Hello",
                            external_post_id: "urn:li:share:1", external_post_url: "https://www.linkedin.com/feed/update/1",
                            published_at: Time.zone.parse("2026-12-08 10:00:00"))
  end

  def endpoint(**attributes)
    workspace.webhook_endpoints.create!(
      { url: "https://hooks.example.com/#{SecureRandom.hex(4)}", events: %w[post.published post.failed] }.merge(attributes)
    )
  end

  it "creates and queues a delivery for each active endpoint that wants the event" do
    wanted = endpoint
    endpoint(events: %w[post.failed])
    endpoint(active: false)
    create(:workspace).webhook_endpoints.create!(url: "https://other.example.com/x", events: %w[post.published])

    expect { described_class.perform_now("post.published", calendar_event.id, "2026-12-08T10:00:01.000Z") }
      .to have_enqueued_job(DeliverWebhookJob).once

    delivery = WebhookDelivery.sole
    expect(delivery.webhook_endpoint).to eq(wanted)
    expect(delivery.payload).to eq(
      "event" => "post.published", "occurred_at" => "2026-12-08T10:00:01.000Z", "workspace_id" => workspace.id,
      "data" => { "calendar_event_id" => calendar_event.id, "draft_id" => draft.id, "platform" => "linkedin",
                  "social_account_id" => account.id, "status" => "published",
                  "published_at" => "2026-12-08T10:00:00Z", "external_post_id" => "urn:li:share:1",
                  "post_url" => "https://www.linkedin.com/feed/update/1" }
    )
  end

  it "adds an error code, and no provider text, to a failure" do
    calendar_event.update_columns(status: CalendarEvent.statuses[:failed], published_at: nil, publish_error: "Provider said: secret detail")
    endpoint

    described_class.perform_now("post.failed", calendar_event.id, "2026-12-08T10:00:01.000Z", "provider_rejected")

    payload = WebhookDelivery.sole.payload
    expect(payload["data"]).to include("status" => "failed", "error_code" => "provider_rejected", "published_at" => nil)
    expect(payload.to_json).not_to include("secret detail")
  end

  it "ignores a calendar event that is gone" do
    endpoint

    expect { described_class.perform_now("post.published", SecureRandom.uuid, "2026-12-08T10:00:01.000Z") }.not_to change(WebhookDelivery, :count)
  end
end
