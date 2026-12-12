# frozen_string_literal: true

module PostImports
  module Importers
    # GET /{threads-user-id}/threads lists the profile's posts, newest first.
    # threads_basic covers it. Reposts of other people's posts are left out.
    class Threads < Base
      FIELDS = "id,text,permalink,timestamp,media_type"
      PAGE_SIZE = 50
      REPOST = "REPOST_FACADE"

      def available?
        !integration.token_expired?
      end

      def unavailable_reason
        "token_expired"
      end

      def posts(since:)
        url = "#{::Threads::OAuthService::API}/#{ERB::Util.url_encode(account.external_id)}/threads"

        collect(since) do |after|
          graph_page(Social::Http.get(url, { fields: FIELDS, limit: PAGE_SIZE, since: since.to_i,
                                             access_token: integration.access_token, after: after }.compact))
        end
      end

      private

      def build(item)
        published_at = time(item["timestamp"])
        return unless item["id"].present? && published_at && item["media_type"] != REPOST

        Post.new(id: item["id"].to_s, url: item["permalink"], text: item["text"], published_at: published_at)
      end
    end
  end
end
