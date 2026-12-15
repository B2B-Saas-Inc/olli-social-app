# frozen_string_literal: true

module PostImports
  module Importers
    # Bluesky's public AppView lists any profile's posts without signing in.
    # Replies and reposts are left out.
    class Bluesky < Base
      URL = "https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed"
      PAGE_SIZE = 100

      def posts(since:)
        collect(since) do |cursor|
          response = Social::Http.get(URL, { actor: did, filter: "posts_no_replies", limit: PAGE_SIZE, cursor: cursor }.compact)
          [response["feed"], response["cursor"]]
        end
      end

      private

      def did
        account.external_id
      end

      def build(item)
        post = item["post"]
        return if item["reason"].present? || post.blank? || post.dig("author", "did") != did

        published_at = time(post.dig("record", "createdAt") || post["indexedAt"])
        key = post["uri"].to_s.split("/").last
        return unless post["uri"].present? && published_at

        Post.new(id: post["uri"], url: "https://bsky.app/profile/#{did}/post/#{key}", text: post.dig("record", "text"),
                 published_at: published_at)
      end
    end
  end
end
