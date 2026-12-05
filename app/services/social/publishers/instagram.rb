# frozen_string_literal: true

module Social
  module Publishers
    # Instagram publishes in two steps: create a media container, wait for
    # Instagram to fetch the file, then publish the container. A video is
    # published as a reel.
    class Instagram < Base
      POLL_SECONDS = 3
      POLL_ATTEMPTS = 20
      VIDEO_POLL = 10.seconds

      def publish
        token = ::Instagram::ConnectionToken.call(@integration)
        reconnect_if_meta_refuses(::Instagram::ReconnectRequiredError) { publish_with(token) }
      end

      private

      def publish_with(token)
        source = video? ? { media_type: "REELS", video_url: media_url } : { image_url: media_url }
        container = Social::Http.post(endpoint("#{@account.external_id}/media"),
                                      source.merge(caption: text, access_token: token))
        container_id = required(container["id"], "media id")
        wait_until_ready(container_id, token)

        published = Social::Http.post(endpoint("#{@account.external_id}/media_publish"),
                                      creation_id: container_id, access_token: token)
        id = required(published["id"], "post id")

        { id: id, url: permalink(id, token) }
      end

      def wait_until_ready(container_id, token)
        return wait_for_video("Instagram", every: VIDEO_POLL) { ready?(container_id, token) } if video?

        POLL_ATTEMPTS.times do
          return if ready?(container_id, token)

          sleep(POLL_SECONDS)
        end
        raise PublishError, "Instagram was still processing the image. Retry in a few minutes."
      end

      def ready?(container_id, token)
        state = Social::Http.get(endpoint(container_id), fields: "status_code", access_token: token)["status_code"]
        raise PublishError, "Instagram could not process the #{video? ? "video" : "image"}." if %w[ERROR EXPIRED].include?(state)

        state == "FINISHED"
      end

      # The post is already live here, so a missing link is not a failure.
      def permalink(media_id, token)
        Social::Http.get(endpoint(media_id), fields: "permalink", access_token: token)["permalink"]
      rescue Faraday::Error, JSON::ParserError
        nil
      end

      def endpoint(path)
        "#{::Instagram::OAuthService.graph_url}/#{path}"
      end
    end
  end
end
