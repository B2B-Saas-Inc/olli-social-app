# frozen_string_literal: true

module Social
  module Publishers
    # Facebook Pages only: Meta's API cannot post to a personal profile.
    class Facebook < Base
      # Facebook answers once it has fetched the video.
      VIDEO_TIMEOUT = 5.minutes

      def publish
        response = reconnect_if_meta_refuses(::Meta::ReconnectRequiredError) { send_post }
        id = required(response["post_id"] || response["id"], "post id")

        { id: id, url: video? ? "https://www.facebook.com/#{@account.external_id}/videos/#{id}" : "https://www.facebook.com/#{id}" }
      end

      private

      def send_post
        return publish_text unless media

        video? ? publish_video : publish_photo
      end

      def publish_text
        Social::Http.post(endpoint("feed"), message: text, access_token: @account.publishing_token)
      end

      def publish_photo
        Social::Http.post(endpoint("photos"), url: media_url, caption: text, access_token: @account.publishing_token)
      end

      def publish_video
        url = endpoint("videos").sub("//graph.facebook.com", "//graph-video.facebook.com")
        Social::Http.post_and_wait(url, { file_url: media_url, description: text, access_token: @account.publishing_token },
                                   timeout: VIDEO_TIMEOUT)
      end

      def endpoint(edge)
        "#{Meta::OAuthService.graph_url}/#{@account.external_id}/#{edge}"
      end
    end
  end
end
