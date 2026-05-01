# frozen_string_literal: true

module Linkedin
  class MessagingService
    LINKEDIN_API_URL = "https://api.linkedin.com/v2"
    LINKEDIN_REST_API_URL = "https://api.linkedin.com/rest"

    class MessagingError < StandardError; end
    class AuthenticationError < MessagingError; end
    class RateLimitError < MessagingError; end

    def initialize(integration:)
      @integration = integration
      @access_token = integration.access_token
    end

    # List conversations for the authenticated LinkedIn user
    # Returns: { conversations: [...], paging: { start, count, total } }
    def list_conversations(start: 0, count: 20)
      response = connection.get("messaging/conversations") do |req|
        req.headers["Authorization"] = "Bearer #{@access_token}"
        req.headers["LinkedIn-Version"] = 1.month.ago.strftime("%Y%m")
        req.headers["X-Restli-Protocol-Version"] = "2.0.0"
        req.params["start"] = start
        req.params["count"] = count
        req.params["q"] = "participants"
      end

      handle_response!(response)

      data = JSON.parse(response.body)

      {
        conversations: (data["elements"] || []).map { |conv| format_conversation(conv) },
        paging: {
          start: data.dig("paging", "start") || start,
          count: data.dig("paging", "count") || count,
          total: data.dig("paging", "total") || 0
        }
      }
    end

    # Get messages for a specific conversation
    # Returns: { messages: [...], paging: { start, count, total } }
    def get_messages(conversation_id:, start: 0, count: 20)
      response = connection.get("messaging/conversations/#{conversation_id}/events") do |req|
        req.headers["Authorization"] = "Bearer #{@access_token}"
        req.headers["LinkedIn-Version"] = 1.month.ago.strftime("%Y%m")
        req.headers["X-Restli-Protocol-Version"] = "2.0.0"
        req.params["start"] = start
        req.params["count"] = count
      end

      handle_response!(response)

      data = JSON.parse(response.body)

      {
        messages: (data["elements"] || []).map { |msg| format_message(msg) },
        paging: {
          start: data.dig("paging", "start") || start,
          count: data.dig("paging", "count") || count,
          total: data.dig("paging", "total") || 0
        }
      }
    end

    # Send a reply in an existing conversation
    # Returns: { message: { id, content, sent_at } }
    def send_reply(conversation_id:, message:)
      sender_urn = @integration.platform_settings&.dig("member_urn") || @integration.platform_settings&.dig("urn")

      body = {
        eventCreate: {
          value: {
            "com.linkedin.voyager.messaging.create.MessageCreate" => {
              body: message,
              attachments: []
            }
          }
        }
      }

      response = connection.post("messaging/conversations/#{conversation_id}/events") do |req|
        req.headers["Authorization"] = "Bearer #{@access_token}"
        req.headers["Content-Type"] = "application/json"
        req.headers["LinkedIn-Version"] = 1.month.ago.strftime("%Y%m")
        req.headers["X-Restli-Protocol-Version"] = "2.0.0"
        req.body = body.to_json
      end

      handle_response!(response)

      result = response.body.present? ? JSON.parse(response.body) : {}

      {
        message: {
          id: result["id"] || SecureRandom.uuid,
          content: message,
          sender: sender_urn,
          sent_at: Time.current.iso8601,
          conversation_id: conversation_id
        }
      }
    end

    # Create a new conversation with a LinkedIn member
    # Returns: { conversation: { id, recipient, first_message } }
    def create_conversation(recipient_linkedin_id:, message:)
      @integration.platform_settings&.dig("member_urn") || @integration.platform_settings&.dig("urn")
      recipient_urn = "urn:li:person:#{recipient_linkedin_id}"

      body = {
        recipients: [recipient_urn],
        subject: "",
        body: message
      }

      response = connection.post("messaging/conversations") do |req|
        req.headers["Authorization"] = "Bearer #{@access_token}"
        req.headers["Content-Type"] = "application/json"
        req.headers["LinkedIn-Version"] = 1.month.ago.strftime("%Y%m")
        req.headers["X-Restli-Protocol-Version"] = "2.0.0"
        req.body = body.to_json
      end

      handle_response!(response)

      result = response.body.present? ? JSON.parse(response.body) : {}

      {
        conversation: {
          id: result["id"] || result.dig("value", "conversationId") || SecureRandom.uuid,
          recipient_linkedin_id: recipient_linkedin_id,
          first_message: message,
          created_at: Time.current.iso8601
        }
      }
    end

    private

    def connection
      @connection ||= Faraday.new(url: LINKEDIN_REST_API_URL) do |f|
        f.request :json
        f.adapter Faraday.default_adapter
        f.options.timeout = 15
        f.options.open_timeout = 5
        f.response :logger, Rails.logger, bodies: false if Rails.env.development?
      end
    end

    def handle_response!(response)
      case response.status
      when 200..299
        # Success
      when 401
        Rails.logger.error("[LinkedInMessaging] Authentication failed: #{response.body}")
        raise AuthenticationError, "LinkedIn authentication failed. Please reconnect your LinkedIn account."
      when 429
        Rails.logger.warn("[LinkedInMessaging] Rate limited: #{response.body}")
        raise RateLimitError, "LinkedIn API rate limit exceeded. Please try again later."
      else
        error_detail = begin
          JSON.parse(response.body)
        rescue JSON::ParserError
          { "message" => response.body }
        end
        Rails.logger.error("[LinkedInMessaging] API error (#{response.status}): #{error_detail}")
        raise MessagingError, "LinkedIn API error (#{response.status}): #{error_detail["message"] || error_detail}"
      end
    end

    def format_conversation(conv)
      participants = conv["participants"]&.map do |p|
        {
          linkedin_id: extract_member_id(p.dig("participantType", "member", "urn") || p["urn"]),
          display_name: p.dig("participantType", "member", "firstName", "localized", "en_US"),
          headline: p.dig("participantType", "member", "headline", "localized", "en_US")
        }
      end || []

      last_event = conv.dig("lastEvent", "eventContent", "messageEvent")

      {
        id: conv["id"] || conv["entityUrn"],
        participants: participants,
        last_message: if last_event
                        {
                          content: last_event.dig("body") || last_event.dig("attributedBody", "text"),
                          sender: extract_member_id(conv.dig("lastEvent", "from")),
                          sent_at: conv.dig("lastEvent", "createdAt") ? Time.at(conv.dig("lastEvent", "createdAt") / 1000).iso8601 : nil
                        }
                      end,
        unread_count: conv["unreadCount"] || 0,
        last_activity_at: conv["lastActivityAt"] ? Time.at(conv["lastActivityAt"] / 1000).iso8601 : nil,
        muted: conv["muted"] || false
      }
    end

    def format_message(msg)
      event_content = msg.dig("eventContent", "messageEvent") || msg.dig("eventContent") || {}

      {
        id: msg["id"] || msg["entityUrn"],
        sender: extract_member_id(msg["from"]),
        content: event_content.dig("body") || event_content.dig("attributedBody", "text") || "",
        sent_at: msg["createdAt"] ? Time.at(msg["createdAt"] / 1000).iso8601 : nil,
        message_type: msg.dig("eventContent", "messageEvent") ? "message" : "event",
        reactions: msg["reactionSummaries"] || []
      }
    end

    def extract_member_id(urn)
      return nil unless urn.is_a?(String)

      urn.split(":").last
    end
  end
end
