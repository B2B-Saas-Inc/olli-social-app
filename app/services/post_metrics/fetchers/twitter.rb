# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # X bills every post it returns, so this runs only on request
    # (PostMetrics::ManualXSync) and reads at most one page of posts.
    class Twitter < Base
      MAX_POSTS = 100

      def available?
        Social::XAccess.allowed?(integration.workspace)
      end

      def unavailable_reason
        "plan"
      end

      def fetch(events)
        by_id = events.first(MAX_POSTS).index_by(&:external_post_id)
        response = ::Twitter::ApiClient.new(integration)
                                       .get("tweets", params: { ids: by_id.keys.join(","), "tweet.fields" => "public_metrics" })

        Array(response["data"]).each_with_object({}) do |post, found|
          event = by_id[post["id"]]
          metrics = post["public_metrics"]
          next unless event && metrics

          found[event] = { "impressions" => metrics["impression_count"], "likes" => metrics["like_count"],
                           "comments" => metrics["reply_count"],
                           "shares" => sum(metrics["retweet_count"], metrics["quote_count"]) }
        end
      end
    end
  end
end
