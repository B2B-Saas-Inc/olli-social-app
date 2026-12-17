# frozen_string_literal: true

require "time"

module CompanyInbox
  module Envelope
    # Ignore public events, groups, other recipients, and malformed identities.
    def self.meta(message, owner)
      sender = message.dig("from", "id")
      to = message.dig("to", "data")
      return unless sender && to.is_a?(Array) && to.one? && !message.dig("to", "paging", "next")

      recipient = to.first["id"]
      return unless recipient && sender != recipient && [sender, recipient].include?(owner)
      return unless message["id"].is_a?(String) && !message["id"].empty?

      outgoing = sender == owner
      other = outgoing ? to.first : message["from"]
      { external_id: message["id"], peer: outgoing ? recipient : sender, name: other["name"].presence || other["username"].presence,
        direction: outgoing ? "outbound" : "inbound", occurred_at: Time.iso8601(message.fetch("created_time")),
        text: message["message"].to_s.empty? ? "[Unsupported attachment or removed message]" : message["message"] }
    end
  end
end
