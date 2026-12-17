# frozen_string_literal: true

module CompanyInbox
  class X
    def initialize(box)
      @owner = box.external_id
      @client = Twitter::ApiClient.new(box.social_account.integration)
    end

    def page(cursor)
      result = @client.get("dm_events", params: {
        event_types: "MessageCreate", "dm_event.fields" => "id,dm_conversation_id,sender_id,text,created_at,event_type",
        expansions: "sender_id", "user.fields" => "name,username,profile_image_url",
        max_results: 100, pagination_token: cursor["after"]
      }.compact)
      raise KeyError if result["errors"].present?

      people = result.dig("includes", "users").to_a.index_by { |user| user["id"] }

      events = result.fetch("data", []).filter_map do |m|
        next unless m["event_type"] == "MessageCreate"

        thread = m.fetch("dm_conversation_id")
        # Only the documented two-user format identifies every recipient.
        next unless thread.match?(/\A\d+-\d+\z/)

        ids = thread.split("-")
        peer = (ids - [@owner]).sole if ids.uniq.size == 2 && ids.include?(@owner)
        next unless peer && ids.include?(m["sender_id"])

        { external_id: m.fetch("id"), thread: thread, peer: peer,
          name: people.dig(peer, "name").presence || people.dig(peer, "username")&.then { |handle| "@#{handle}" },
          avatar: people.dig(m["sender_id"], "profile_image_url"),
          direction: m["sender_id"] == @owner ? "outbound" : "inbound",
          text: m["text"].presence || "[Unsupported attachment]", occurred_at: Time.iso8601(m.fetch("created_at")) }
      end
      after = result.dig("meta", "next_token")
      [events, after.present? && events.none? { |m| m[:occurred_at] < 7.days.ago } ? { after: after } : {}]
    end

    def send_reply(thread, text)
      raise ArgumentError unless thread.external_id.match?(/\A\d+-\d+\z/)

      result = @client.post("dm_conversations/#{thread.external_id}/messages", body: { text: text }).fetch("data")
      result.fetch("dm_event_id") if result["dm_conversation_id"] == thread.external_id
    end
  end
end
