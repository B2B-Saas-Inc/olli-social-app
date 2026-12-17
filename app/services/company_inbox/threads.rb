# frozen_string_literal: true

module CompanyInbox
  class Threads
    API = ::Threads::OAuthService::API
    FIELDS = "id,username,text,timestamp"

    def initialize(box)
      @owner = box.external_id
      @account = box.social_account
      @http = Social::Http.connection(headers: { "Authorization" => "Bearer #{@account.integration.access_token}" })
    end

    def page(cursor)
      posts = cursor.fetch("posts", [])
      return conversations(posts, cursor) if posts.any?

      mentions = cursor["phase"] != "posts"
      data, following = get(mentions ? "me/mentions" : "me/threads", mentions ? FIELDS : "id", cursor["next"])
      if mentions
        [events(data), following ? { "next" => following } : { "phase" => "posts" }]
      else
        [[], checkpoint(data.map { |row| row.fetch("id") }, following)]
      end
    end

    def send_reply(thread, text)
      container = post("threads", media_type: "TEXT", text: text, reply_to_id: thread.external_id)
      post("threads_publish", creation_id: container)
    end

    private

    def post(path, params)
      Social::Http.parse(@http.post("#{API}/#{@owner}/#{path}", params)).fetch("id")
    end

    def get(path, fields, after)
      params = { fields: fields, limit: 50, after: after }.compact
      params[:since] = 7.days.ago.to_i if path.start_with?("me/")
      data = Social::Http.parse(@http.get("#{API}/#{path}", params))
      following = data.dig("paging", "cursors", "after") if data.dig("paging", "next").present?
      [data.fetch("data"), following]
    end

    def conversations(posts, cursor)
      raise ArgumentError unless posts.first.match?(/\A\d+\z/)

      rows, after = get("#{posts.first}/conversation", FIELDS, cursor["after"])
      [events(rows), checkpoint(after ? posts : posts.drop(1), cursor["next"], after)]
    end

    def checkpoint(posts, following, after = nil)
      return {} if posts.empty? && !following

      { "phase" => "posts", "posts" => posts, "next" => following, "after" => after }.compact
    end

    # One target per mention/reply; overlapping feeds deduplicate by post ID.
    def events(rows)
      rows.filter_map do |row|
        next if row.fetch("username") == @account.handle

        { thread: row.fetch("id"), external_id: row.fetch("id"), peer: row.fetch("username"), sender: row.fetch("username"),
          direction: "inbound", occurred_at: Time.iso8601(row.fetch("timestamp")), text: row["text"].presence || "[Media]" }
      end
    end
  end
end
