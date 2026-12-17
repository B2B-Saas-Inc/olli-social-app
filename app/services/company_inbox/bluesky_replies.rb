# frozen_string_literal: true

module CompanyInbox
  # Replies to the account's own recent Bluesky posts, read from the public
  # AppView. A conversation is one direct reply and the replies under it.
  class BlueskyReplies
    APPVIEW = ::Bluesky::Posts::APPVIEW

    def initialize(box)
      @owner = box.external_id
      @account = box.social_account
    end

    def page(cursor)
      posts = cursor["posts"]
      return [[], posts_checkpoint(recent)] unless posts

      uri, title, link = posts.first
      thread = Social::Http.get("#{APPVIEW}/app.bsky.feed.getPostThread", uri: uri, depth: 2).fetch("thread")
      events = thread["replies"].to_a.flat_map { |reply| branch(reply) }
      events.each { |event| event.merge!(title: title, url: link) }
      [events, posts_checkpoint(posts.drop(1))]
    end

    # The reply goes under the visitor's reply, signed by the account's own session.
    def send_reply(thread, text)
      Social::EngagementDelivery.new(actor: @account, post: thread.external_id, kind: "comment", body: text).call
    end

    private

    def recent
      feed = Social::Http.get("#{APPVIEW}/app.bsky.feed.getAuthorFeed", actor: @owner, limit: 25, filter: "posts_and_author_threads")
      feed.fetch("feed").filter_map do |item|
        post = item.fetch("post")
        next unless post.dig("author", "did") == @owner && post["replyCount"].to_i.positive? && ::Bluesky::Posts::AT_URI.match?(post["uri"].to_s)

        key = post["uri"].split("/").last
        [post["uri"], post.dig("record", "text").to_s.truncate(120).presence, "https://bsky.app/profile/#{@owner}/post/#{key}"]
      end
    end

    def branch(reply)
      top = reply["post"]
      return [] unless top && top["author"] && ::Bluesky::Posts::AT_URI.match?(top["uri"].to_s)

      [event(top, top, true), *reply["replies"].to_a.filter_map { |child| event(child["post"], top, false) if child.dig("post", "author") }]
    end

    def event(post, top, root)
      author = post.fetch("author")
      own = author.fetch("did") == @owner
      name = author["handle"].presence || "Someone"
      { thread: top.fetch("uri"), external_id: post.fetch("uri"), peer: root && !own ? name : "Reply", root: root && !own,
        sender: own ? nil : name, avatar: author["avatar"], direction: own ? "outbound" : "inbound",
        occurred_at: Time.iso8601(post.dig("record", "createdAt")), text: post.dig("record", "text").presence || "[Media]" }
    end

    def posts_checkpoint(posts)
      posts.empty? ? {} : { "posts" => posts }
    end
  end
end
