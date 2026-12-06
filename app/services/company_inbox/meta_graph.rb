# frozen_string_literal: true

module CompanyInbox
  class MetaGraph
    def initialize(box)
      @box = box
      account = box.social_account
      token = box.platform == "facebook" ? account.access_token : Instagram::ConnectionToken.call(account.integration)
      @http = Social::Http.connection(headers: { "Authorization" => "Bearer #{token}" })
    end

    # Cursors only, never follow a provider-supplied URL or persist a Page token.
    def page(cursor)
      thread = cursor["thread"]
      following = cursor["following"]
      peer = cursor["peer"]
      unless thread
        platform = @box.platform == "facebook" ? "messenger" : "instagram"
        result = get(@box.external_id, "conversations",
                     fields: "id,updated_time,participants", folder: "inbox", limit: 1, platform: platform, after: cursor["after"])
        item = result.fetch("data").first
        return [[], {}] unless item && Time.iso8601(item.fetch("updated_time")) >= 7.days.ago

        thread = item.fetch("id")
        following = next_cursor(result)
        participants = item.dig("participants", "data").to_a.pluck("id")
        if participants.uniq.size != 2 || participants.exclude?(@box.external_id) || item.dig("participants", "paging", "next")
          return [[], following ? { after: following } : {}]
        end

        peer = (participants - [@box.external_id]).first
      end
      result = get(thread, "messages", fields: "id,from,to,message,created_time", limit: 50, after: cursor["messages"])
      events = result.fetch("data").filter_map { |m| Envelope.meta(m, @box.external_id)&.merge(thread: thread) }
      events.select! { |event| event[:peer] == peer }
      after = next_cursor(result)
      checkpoint = if after && events.none? { |m| m[:occurred_at] < 7.days.ago }
                     { thread: thread, peer: peer, following: following, messages: after }
                   elsif following
                     { after: following }
                   else
                     {}
                   end
      [events, checkpoint]
    end

    def send_reply(thread, text)
      payload = { recipient: { id: thread.peer }, message: { text: text } }
      payload[:messaging_type] = "RESPONSE" if @box.platform == "facebook"
      response = @http.post(url(@box.external_id, "messages"), payload.to_json, "Content-Type" => "application/json")
      result = JSON.parse(response.body)
      result.fetch("message_id") if result["recipient_id"] == thread.peer
    end

    private

    def get(id, edge, **params)
      JSON.parse(@http.get(url(id, edge), params.compact).body)
    end

    def url(id, edge)
      raise ArgumentError unless id.match?(/\A[\w.:-]+\z/)

      "#{Meta::OAuthService.graph_url}/#{id}/#{edge}"
    end

    def next_cursor(result)
      result.dig("paging", "cursors", "after") if result.dig("paging", "next").present?
    end
  end
end
