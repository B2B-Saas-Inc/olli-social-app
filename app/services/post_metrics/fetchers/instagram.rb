# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # Likes and comments come with instagram_basic. Views, shares and saves need
    # instagram_manage_insights, which the login configuration has to request.
    class Instagram < Base
      INSIGHTS_SCOPE = ::Instagram::OAuthService::INSIGHTS_SCOPE
      BATCH = 50
      BASIC = "like_count,comments_count"
      INSIGHTS = "insights.metric(views,shares,saved)"

      def fetch(events)
        token = ::Instagram::ConnectionToken.call(integration)

        events.each_slice(BATCH).with_object({}) do |slice, found|
          by_id = slice.index_by(&:external_post_id)
          read(by_id, token).each do |id, media|
            event = by_id[id]
            next unless event && media.is_a?(Hash)

            insights = insight_values(media.dig("insights", "data"))
            found[event] = { "likes" => media["like_count"], "comments" => media["comments_count"],
                             "views" => insights["views"], "shares" => insights["shares"] }
          end
        end
      end

      private

      def insights?
        integration.scopes.to_a.include?(INSIGHTS_SCOPE)
      end

      # Instagram turns a whole batch down when one media item has no insights
      # (a story that has expired, say), so that batch is read again without them.
      def read(by_id, token)
        params = { ids: by_id.keys.join(","), access_token: token }
        return get(params.merge(fields: BASIC)) unless insights?

        get(params.merge(fields: "#{BASIC},#{INSIGHTS}"))
      rescue Faraday::BadRequestError
        get(params.merge(fields: BASIC))
      end

      def get(params)
        Social::Http.get("#{::Instagram::OAuthService.graph_url}/", params)
      end
    end
  end
end
