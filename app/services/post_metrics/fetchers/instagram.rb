# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # Likes and comments come with instagram_basic. Views, shares and saves need
    # instagram_manage_insights, which the login configuration has to request.
    # Graph API v26.0 and later refuse the ids= parameter, so each media item is
    # read on its own with GET /{media-id}?fields=...
    class Instagram < Base
      INSIGHTS_SCOPE = ::Instagram::OAuthService::INSIGHTS_SCOPE
      BASIC = "like_count,comments_count"
      INSIGHTS = "insights.metric(views,shares,saved)"

      def fetch(events)
        token = ::Instagram::ConnectionToken.call(integration)
        @error = nil

        found = events.each_with_object({}) do |event, result|
          media = read(event.external_post_id, token)
          next unless media.is_a?(Hash)

          insights = insight_values(media.dig("insights", "data"))
          result[event] = { "likes" => media["like_count"], "comments" => media["comments_count"],
                            "views" => insights["views"], "shares" => insights["shares"] }
        end
        # Not one item could be read: the read failed, and says why.
        raise @error if found.empty? && @error

        found
      end

      private

      def insights?
        integration.scopes.to_a.include?(INSIGHTS_SCOPE)
      end

      # Instagram refuses insights for some media (a story that has expired, say),
      # so that item is read again without them. An item that cannot be read at
      # all (deleted, say) is skipped. An expired token is not retried.
      def read(id, token)
        return basic(id, token) unless insights?

        get(id, "#{BASIC},#{INSIGHTS}", token)
      rescue Faraday::UnauthorizedError
        raise
      rescue Faraday::BadRequestError
        basic(id, token)
      end

      def basic(id, token)
        get(id, BASIC, token)
      rescue Faraday::UnauthorizedError
        raise
      rescue Faraday::ClientError => e
        @error = e
        nil
      end

      def get(id, fields, token)
        Social::Http.get("#{::Instagram::OAuthService.graph_url}/#{ERB::Util.url_encode(id)}",
                         fields: fields, access_token: token)
      end
    end
  end
end
