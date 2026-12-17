# frozen_string_literal: true

module CompanyInbox
  # First-level comments on the company Page's own recent posts, read and
  # answered as the Page. LinkedIn names a commenter only by member URN, and
  # has no API for Page or member messages without a partner grant.
  class LinkedinComments
    COMMENT = /\Aurn:li:comment:\((urn:li:[a-zA-Z]+:\d+),\d+\)\z/

    def initialize(box)
      @page = "urn:li:organization:#{box.external_id}"
      @client = ::Linkedin::ApiClient.new(box.social_account.integration)
    end

    def page(cursor)
      posts = cursor["posts"]
      return [[], checkpoint(recent)] unless posts

      urn, title = posts.first
      start = cursor["start"].to_i
      data = @client.get("/rest/socialActions/#{ERB::Util.url_encode(urn)}/comments", params: { count: 50, start: start })
      rows = data["elements"].to_a
      events = rows.filter_map { |row| event(row, title, urn) }
      more = rows.size == 50 && events.none? { |event| event[:occurred_at] < 7.days.ago }
      [events, checkpoint(more ? posts : posts.drop(1), more ? start + 50 : nil)]
    end

    def send_reply(thread, text)
      post = thread.external_id[COMMENT, 1] || raise(ArgumentError)
      body = { actor: @page, object: post, parentComment: thread.external_id, message: { text: text } }
      result = @client.post("/rest/socialActions/#{ERB::Util.url_encode(post)}/comments", body: body)
      result["id"].presence || result["commentUrn"].presence
    end

    private

    def recent
      data = @client.get("/rest/posts", params: { author: @page, q: "author", count: 20, sortBy: "LAST_MODIFIED" })
      data["elements"].to_a.filter_map do |post|
        [post["id"], ::Linkedin::Commentary.plain(post["commentary"]).to_s.truncate(120).presence] if post["id"].to_s.start_with?("urn:li:")
      end
    end

    def event(row, title, post)
      urn = row["commentUrn"].presence || row["$URN"].presence
      return unless urn&.match?(COMMENT) && row["parentComment"].blank?

      own = row["actor"] == @page
      { thread: urn, external_id: urn, peer: "LinkedIn member", root: false, sender: own ? nil : "LinkedIn member",
        direction: own ? "outbound" : "inbound", occurred_at: Time.zone.at(row.dig("created", "time").to_i / 1000.0),
        text: ::Linkedin::Commentary.plain(row.dig("message", "text")).presence || "[Media]",
        title: title, url: "https://www.linkedin.com/feed/update/#{post}/" }
    end

    def checkpoint(posts, start = nil)
      return {} if posts.empty?

      { "posts" => posts, "start" => start }.compact
    end
  end
end
