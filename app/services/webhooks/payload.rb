# frozen_string_literal: true

module Webhooks
  # The JSON body of a post.published or post.failed call.
  module Payload
    def self.post(event_name, calendar_event, occurred_at:, error_code: nil)
      failed = event_name == "post.failed"
      data = {
        calendar_event_id: calendar_event.id,
        draft_id: calendar_event.draft_id,
        platform: calendar_event.platform,
        social_account_id: calendar_event.social_account_id,
        status: failed ? "failed" : "published",
        published_at: calendar_event.published_at&.iso8601,
        external_post_id: calendar_event.external_post_id,
        post_url: calendar_event.external_post_url
      }
      data[:error_code] = error_code.presence || "publish_failed" if failed
      { event: event_name, occurred_at: occurred_at, workspace_id: calendar_event.workspace_id, data: data }
    end

    def self.test(workspace_id, occurred_at: Time.current.iso8601(3))
      {
        event: "post.published", occurred_at: occurred_at, workspace_id: workspace_id, test: true,
        data: { calendar_event_id: SecureRandom.uuid, draft_id: nil, platform: "linkedin",
                social_account_id: nil, status: "published", published_at: occurred_at,
                external_post_id: "test", post_url: nil }
      }
    end
  end
end
