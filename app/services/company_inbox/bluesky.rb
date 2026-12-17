# frozen_string_literal: true

module CompanyInbox
  class Bluesky
    def initialize(box)
      @owner = box.external_id
      integration = box.social_account.integration
      @pds = integration.platform_settings.fetch("pds")
      raise Social::PublishError unless ::Bluesky::OAuthService::PDS.match?(@pds)

      @session = ::Bluesky::Session.new(integration, @owner).connect!
    end

    def page(cursor)
      queue = cursor.fetch("queue", [])
      return messages(cursor, queue) if queue.any?

      data = get("listConvos", cursor: cursor["next"], limit: 50)
      targets = data.fetch("convos").filter_map do |convo|
        peer = recipient(convo)
        next unless peer
        next if convo.dig("lastMessage", "sentAt") && Time.iso8601(convo.dig("lastMessage", "sentAt")) < 7.days.ago

        person = convo.fetch("members").find { |member| member["did"] == peer }
        [convo.fetch("id"), peer, person["displayName"].presence || person["handle"], person["avatar"]]
      end
      [[], checkpoint(targets, data["cursor"])]
    end

    def send_reply(thread, text)
      convo = get("getConvo", convoId: thread.external_id).fetch("convo")
      same_pair = convo["id"] == thread.external_id && recipient(convo) == thread.peer
      raise Reply::Refused, "Conversation participants changed." unless same_pair

      body = { convoId: thread.external_id, message: { text: text } }.to_json
      @session.oauth.signed(:post, url("sendMessage"), token: @session.token, chat: true, body: body, type: "application/json").fetch("id")
    end

    private

    def recipient(convo)
      ids = convo.fetch("members").map { |member| member.fetch("did") }
      return unless ids.size == 2 && ids.include?(@owner) && ids.uniq.size == 2
      return if convo["status"] && convo["status"] != "accepted"

      (ids - [@owner]).first
    end

    def messages(cursor, queue)
      id, peer, name, avatar = queue.first
      data = get("getMessages", convoId: id, cursor: cursor["after"], limit: 100)
      events = data.fetch("messages").filter_map do |msg|
        sender = msg.dig("sender", "did")
        next unless [peer, @owner].include?(sender)

        { thread: id, peer: peer, name: name, avatar: avatar,
          external_id: msg.fetch("id"), direction: sender == @owner ? "outbound" : "inbound",
          occurred_at: Time.iso8601(msg.fetch("sentAt")), text: msg["text"].presence || "[Attachment or deleted message]" }
      end
      after = data["cursor"] unless events.any? { |event| event[:occurred_at] < 7.days.ago }
      [events, checkpoint(after ? queue : queue.drop(1), cursor["next"], after)]
    end

    def checkpoint(queue, following, after = nil)
      { "queue" => queue.presence, "next" => following, "after" => after }.compact
    end

    def url(method)
      "#{@pds}/xrpc/chat.bsky.convo.#{method}"
    end

    def get(method, params)
      @session.oauth.signed(:get, url(method), token: @session.token, chat: true, query: params.compact)
    end
  end
end
