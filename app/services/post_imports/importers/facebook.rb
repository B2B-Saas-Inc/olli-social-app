# frozen_string_literal: true

module PostImports
  module Importers
    # GET /{page-id}/posts lists the Page's own posts (not visitors'), read with
    # the Page's token. Olli keeps a video it published under the video's id, so
    # a video post's attachment id is matched too.
    class Facebook < Base
      FIELDS = "id,message,created_time,permalink_url,attachments{media_type,target{id}}"
      PAGE_SIZE = 50

      def posts(since:)
        url = "#{::Meta::OAuthService.graph_url}/#{ERB::Util.url_encode(account.external_id)}/posts"

        collect(since) do |after|
          graph_page(Social::Http.get(url, { fields: FIELDS, limit: PAGE_SIZE, since: since.to_i,
                                             access_token: account.publishing_token, after: after }.compact))
        end
      end

      private

      def build(item)
        published_at = time(item["created_time"])
        return unless item["id"].present? && published_at

        Post.new(id: item["id"].to_s, url: item["permalink_url"], text: item["message"], published_at: published_at,
                 other_ids: video_ids(item))
      end

      def video_ids(item)
        Array(item.dig("attachments", "data")).filter_map do |attachment|
          attachment.dig("target", "id")&.to_s if attachment["media_type"].to_s.start_with?("video")
        end
      end
    end
  end
end
