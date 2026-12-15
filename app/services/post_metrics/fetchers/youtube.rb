# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # videos.list with part=statistics; the youtube.readonly scope covers it.
    class Youtube < Base
      BATCH = 50

      def fetch(events)
        http = Social::Http.connection(headers: { "Authorization" => "Bearer #{::Youtube::OAuthService.access_token(integration)}" })

        events.each_slice(BATCH).with_object({}) do |slice, found|
          by_id = slice.index_by(&:external_post_id)
          response = http.get("#{::Youtube::OAuthService::API}/videos", part: "statistics", id: by_id.keys.join(","))
          Social::Http.parse(response).fetch("items", []).each do |video|
            event = by_id[video["id"]]
            next unless event

            stats = video["statistics"] || {}
            # A channel can hide its like count; leave it out rather than say zero.
            found[event] = { "views" => stats["viewCount"], "likes" => stats["likeCount"],
                             "comments" => stats["commentCount"] }
          end
        end
      end
    end
  end
end
