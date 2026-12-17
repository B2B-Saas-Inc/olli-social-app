# frozen_string_literal: true

module CompanyInbox
  # Comments on a Facebook Page's or an Instagram professional account's own
  # recent posts. A conversation is one top-level comment and its replies.
  class MetaComments
    POSTS = 25

    def initialize(box)
      @box = box
      account = box.social_account
      @facebook = box.platform == "facebook"
      @handle = account.handle
      token = @facebook ? account.access_token : Instagram::ConnectionToken.call(account.integration)
      @http = Social::Http.connection(headers: { "Authorization" => "Bearer #{token}" })
    end

    # First the recent posts, then one page of comments at a time.
    def page(cursor)
      posts = cursor["posts"]
      return [[], checkpoint(recent)] unless posts

      id, title, link = posts.first
      result = @facebook ? facebook(id, cursor["after"]) : instagram(id, cursor["after"])
      events = result.fetch("data").flat_map { |row| @facebook ? facebook_events(row) : instagram_events(row) }
      events.each { |event| event.merge!(title: title, url: link) }
      after = following(result) unless events.any? { |event| event[:occurred_at] < 7.days.ago }
      [events, checkpoint(after ? posts : posts.drop(1), after)]
    end

    def send_reply(thread, text)
      edge = @facebook ? "comments" : "replies"
      Social::Http.parse(@http.post(url(thread.external_id, edge), message: text)).fetch("id")
    end

    private

    def recent
      if @facebook
        rows = get(@box.external_id, "published_posts", fields: "id,message,permalink_url", limit: POSTS).fetch("data")
        rows.map { |row| [row.fetch("id"), row["message"].to_s.truncate(120).presence, row["permalink_url"]] }
      else
        rows = get(@box.external_id, "media", fields: "id,caption,permalink,comments_count", limit: POSTS).fetch("data")
        rows.select { |row| row["comments_count"].to_i.positive? }
            .map { |row| [row.fetch("id"), row["caption"].to_s.truncate(120).presence, row["permalink"]] }
      end
    end

    def facebook(post, after)
      get(post, "comments", filter: "stream", order: "reverse_chronological", limit: 100, after: after,
                            fields: "id,from{id,name,picture{url}},message,created_time,parent{id}")
    end

    def instagram(media, after)
      nested = "replies{id,text,username,timestamp}"
      get(media, "comments", fields: "id,text,username,timestamp,#{nested}", limit: 50, after: after)
    end

    def facebook_events(row)
      own = row.dig("from", "id") == @box.external_id
      parent = row.dig("parent", "id")
      [event(parent || row.fetch("id"), row.fetch("id"), own, row.dig("from", "name"), row["message"], row.fetch("created_time"), !parent)
        .merge(avatar: row.dig("from", "picture", "data", "url"))]
    end

    def instagram_events(row)
      top = row.fetch("id")
      [row, *row.dig("replies", "data").to_a].map do |item|
        event(top, item.fetch("id"), item["username"] == @handle, item["username"], item["text"], item.fetch("timestamp"), item.equal?(row))
      end
    end

    def event(thread, id, own, author, text, time, root)
      name = author.presence || "Someone"
      { thread: thread, external_id: id, peer: root && !own ? name : "Comment", root: root && !own,
        sender: own ? nil : name, direction: own ? "outbound" : "inbound",
        occurred_at: Time.iso8601(time), text: text.presence || "[Media or removed comment]" }
    end

    def checkpoint(posts, after = nil)
      return {} if posts.empty?

      { "posts" => posts, "after" => after }.compact
    end

    def get(id, edge, **params)
      Social::Http.parse(@http.get(url(id, edge), params.compact))
    end

    def url(id, edge)
      raise ArgumentError unless id.to_s.match?(/\A[\w.:-]+\z/)

      "#{Meta::OAuthService.graph_url}/#{id}/#{edge}"
    end

    def following(result)
      result.dig("paging", "cursors", "after") if result.dig("paging", "next").present?
    end
  end
end
