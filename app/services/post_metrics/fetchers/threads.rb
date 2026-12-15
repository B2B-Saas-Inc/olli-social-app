# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # Threads has no counts without threads_manage_insights, so a profile
    # connected before Olli asked for it is skipped until it reconnects.
    class Threads < Base
      SCOPE = "threads_manage_insights"
      METRICS = "views,likes,replies,reposts,quotes,shares"

      def available?
        integration.scopes.to_a.include?(SCOPE) && !integration.token_expired?
      end

      def unavailable_reason
        integration.token_expired? ? "token_expired" : "missing_permission"
      end

      def fetch(events)
        events.each_with_object({}) do |event, found|
          response = Social::Http.get("#{::Threads::OAuthService::API}/#{event.external_post_id}/insights",
                                      metric: METRICS, access_token: integration.access_token)
          values = insight_values(response["data"])
          next if values.empty?

          found[event] = { "views" => values["views"], "likes" => values["likes"], "comments" => values["replies"],
                           "shares" => sum(values["reposts"], values["quotes"], values["shares"]) }
        end
      end
    end
  end
end
