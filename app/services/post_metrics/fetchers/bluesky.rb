# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # Bluesky's public AppView answers for any post without signing in.
    class Bluesky < Base
      URL = "https://public.api.bsky.app/xrpc/app.bsky.feed.getPosts"
      BATCH = 25

      def fetch(events)
        events.each_slice(BATCH).with_object({}) do |slice, found|
          by_uri = slice.index_by(&:external_post_id)
          Social::Http.parse(connection.get(URL, uris: by_uri.keys)).fetch("posts", []).each do |post|
            event = by_uri[post["uri"]]
            next unless event

            found[event] = { "likes" => post["likeCount"], "comments" => post["replyCount"],
                             "shares" => sum(post["repostCount"], post["quoteCount"]) }
          end
        end
      end

      private

      # getPosts takes uris=a&uris=b, not uris[]=a.
      def connection
        Social::Http.connection.tap { |conn| conn.options.params_encoder = Faraday::FlatParamsEncoder }
      end
    end
  end
end
