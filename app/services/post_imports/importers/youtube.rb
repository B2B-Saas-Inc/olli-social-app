# frozen_string_literal: true

module PostImports
  module Importers
    # A channel's uploads playlist lists its videos, newest first; the
    # youtube.readonly scope covers it. Private videos are not posts anyone
    # sees, so they are left out (Olli's own private uploads are already known).
    class Youtube < Base
      PAGE_SIZE = 50

      def posts(since:)
        http = Social::Http.connection(headers: { "Authorization" => "Bearer #{::Youtube::OAuthService.access_token(integration)}" })
        playlist = uploads_playlist(http)
        return [] if playlist.blank?

        collect(since) do |page_token|
          response = Social::Http.parse(http.get("#{::Youtube::OAuthService::API}/playlistItems",
                                                 { part: "snippet,contentDetails,status", playlistId: playlist,
                                                   maxResults: PAGE_SIZE, pageToken: page_token }.compact))
          [response["items"], response["nextPageToken"]]
        end
      end

      private

      def uploads_playlist(http)
        response = Social::Http.parse(http.get("#{::Youtube::OAuthService::API}/channels", part: "contentDetails", id: account.external_id))
        Array(response["items"]).first&.dig("contentDetails", "relatedPlaylists", "uploads")
      end

      def build(item)
        id = item.dig("contentDetails", "videoId")
        published_at = time(item.dig("contentDetails", "videoPublishedAt"))
        return if id.blank? || published_at.nil? || item.dig("status", "privacyStatus") == "private"

        Post.new(id: id, url: "https://www.youtube.com/watch?v=#{id}", title: item.dig("snippet", "title"),
                 text: item.dig("snippet", "description"), published_at: published_at)
      end
    end
  end
end
