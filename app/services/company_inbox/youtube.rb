# frozen_string_literal: true

module CompanyInbox
  class Youtube
    API = ::Youtube::OAuthService::API

    def initialize(box)
      @owner = box.external_id
      token = ::Youtube::OAuthService.access_token(box.social_account.integration)
      @http = Social::Http.connection(headers: { "Authorization" => "Bearer #{token}" })
    end

    # Embedded replies are only a sample. Page every parent independently.
    def page(cursor)
      parents = cursor.fetch("parents", [])
      return replies(cursor, parents) if parents.any?

      data = get("commentThreads", allThreadsRelatedToChannelId: @owner, order: "time", pageToken: cursor["next"])
      events = data.fetch("items").filter_map do |item|
        snippet = item.fetch("snippet")
        next unless snippet["channelId"] == @owner && snippet["isPublic"] != false

        top = snippet.fetch("topLevelComment")
        parents << top.fetch("id") if snippet.fetch("totalReplyCount").positive?
        event(top, top.fetch("id"))
      end
      following = data["nextPageToken"] unless events.any? { |event| event[:occurred_at] < 7.days.ago }
      [events, checkpoint(parents, following)]
    end

    def send_reply(thread, text)
      payload = { snippet: { parentId: thread.external_id, textOriginal: text } }
      response = @http.post("#{API}/comments?part=snippet", payload.to_json, "Content-Type" => "application/json")
      Social::Http.parse(response).fetch("id")
    end

    private

    def get(path, params)
      Social::Http.parse(@http.get("#{API}/#{path}", params.compact.merge(part: "snippet", textFormat: "plainText", maxResults: 100)))
    end

    def replies(cursor, parents)
      parent = parents.first
      data = get("comments", parentId: parent, pageToken: cursor["after"])
      events = data.fetch("items").filter_map { |item| event(item, parent) if item.dig("snippet", "parentId") == parent }
      token = data["nextPageToken"]
      [events, checkpoint(token ? parents : parents.drop(1), cursor["next"], token)]
    end

    def checkpoint(parents, following, after = nil)
      { "parents" => parents.presence, "next" => following, "after" => after }.compact
    end

    def event(item, parent)
      snippet = item.fetch("snippet")
      own = snippet.dig("authorChannelId", "value") == @owner
      name = snippet["authorDisplayName"].presence || "Someone"
      root = item.fetch("id") == parent && !own
      { thread: parent, peer: root ? name : "Comment", root: root, external_id: item.fetch("id"),
        sender: own ? nil : name, avatar: snippet["authorProfileImageUrl"],
        direction: own ? "outbound" : "inbound", occurred_at: Time.iso8601(snippet.fetch("publishedAt")),
        text: snippet.fetch("textDisplay") }
    end
  end
end
