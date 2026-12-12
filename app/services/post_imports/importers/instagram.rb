# frozen_string_literal: true

module PostImports
  module Importers
    # GET /{ig-user-id}/media lists the account's feed posts, reels and
    # carousels (not stories), newest first. instagram_basic covers it.
    class Instagram < Base
      FIELDS = "id,caption,permalink,timestamp,media_type"
      PAGE_SIZE = 50

      def posts(since:)
        token = ::Instagram::ConnectionToken.call(integration)
        url = "#{::Instagram::OAuthService.graph_url}/#{ERB::Util.url_encode(account.external_id)}/media"

        collect(since) do |after|
          graph_page(Social::Http.get(url, { fields: FIELDS, limit: PAGE_SIZE, access_token: token, after: after }.compact))
        end
      end

      private

      def build(item)
        published_at = time(item["timestamp"])
        return unless item["id"].present? && published_at

        Post.new(id: item["id"].to_s, url: item["permalink"], text: item["caption"], published_at: published_at)
      end
    end
  end
end
