# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # Reactions, comments and shares need pages_read_engagement, which every
    # Facebook connection has. Views need read_insights. Meta retired
    # post_impressions; post_media_view is its replacement.
    class Facebook < Base
      INSIGHTS_SCOPE = "read_insights"
      BATCH = 50
      COUNTS = "reactions.summary(total_count).limit(0),comments.summary(total_count).limit(0)"

      def fetch(events)
        found = {}
        # Each Page answers with its own token.
        events.group_by(&:social_account).each do |account, page_events|
          videos, posts = page_events.partition { |event| event.external_post_url.to_s.include?("/videos/") }
          read(posts, post_fields, account.publishing_token, found)
          # A video is not a post: it has no shares field.
          read(videos, COUNTS, account.publishing_token, found)
        end
        found
      end

      private

      def insights?
        integration.scopes.to_a.include?(INSIGHTS_SCOPE)
      end

      def post_fields
        fields = "#{COUNTS},shares"
        insights? ? "#{fields},insights.metric(post_media_view)" : fields
      end

      def read(events, fields, token, found)
        events.each_slice(BATCH) do |slice|
          by_id = slice.index_by(&:external_post_id)
          response = Social::Http.get("#{::Meta::OAuthService.graph_url}/",
                                      ids: by_id.keys.join(","), fields: fields, access_token: token)
          response.each do |id, post|
            event = by_id[id]
            next unless event && post.is_a?(Hash)

            found[event] = { "likes" => post.dig("reactions", "summary", "total_count"),
                             "comments" => post.dig("comments", "summary", "total_count"),
                             "shares" => post.dig("shares", "count") || (0 if fields.include?("shares")),
                             "views" => insight_values(post.dig("insights", "data"))["post_media_view"] }
          end
        end
      end
    end
  end
end
