# frozen_string_literal: true

module Social
  module Publishers
    # Instagram publishes in two steps: create a media container, wait for
    # Instagram to fetch the file, then publish the container. A video is
    # published as a reel. Several images become a carousel: a container for each
    # image, then a CAROUSEL container that lists them and carries the caption.
    # Instagram crops every image to the first one's shape.
    class Instagram < Base
      # Between readiness checks the job is rescheduled, not asleep (NotReady).
      POLL_SECONDS = 5.seconds
      POLL_ATTEMPTS = 20
      VIDEO_POLL = 10.seconds

      def publish
        token = ::Instagram::ConnectionToken.call(@integration)
        reconnect_if_meta_refuses(::Instagram::ReconnectRequiredError) { publish_with(token) }
      end

      private

      # Each container made is recorded (checkpoint!), so a run that comes back
      # after NotReady picks up the same containers instead of making more.
      def publish_with(token)
        container_id = state["container_id"] || recorded("container_id", several? ? carousel_container(token) : single_container(token))
        wait_until_ready(container_id, token)

        published = Social::Http.post(endpoint("#{@account.external_id}/media_publish"),
                                      creation_id: container_id, access_token: token)
        id = required(published["id"], "post id")

        { id: id, url: permalink(id, token) }
      end

      def single_container(token)
        source = video? ? { media_type: "REELS", video_url: media_url } : image_source(attachments.first)
        create_container(source.merge(caption: text), token)
      end

      # Each image must be ready before the carousel that lists it is made.
      def carousel_container(token)
        children = Array(state["children"]).dup
        attachments.drop(children.size).each do |item|
          children << create_container(image_source(item).merge(is_carousel_item: true), token)
          checkpoint!("children" => children.dup)
        end
        children.each { |id| wait_until_ready(id, token) }
        create_container({ media_type: "CAROUSEL", children: children.join(","), caption: text }, token)
      end

      def recorded(key, value)
        checkpoint!(key => value)
        value
      end

      def image_source(item)
        source = { image_url: media_url(item[:blob]) }
        source[:alt_text] = item[:alt] if item[:alt].present?
        source
      end

      def create_container(params, token)
        container = Social::Http.post(endpoint("#{@account.external_id}/media"), params.merge(access_token: token))
        required(container["id"], "media id")
      end

      # One status check per run for a container not yet known to be ready.
      def wait_until_ready(container_id, token)
        return if Array(state["ready"]).include?(container_id)
        return checkpoint!("ready" => Array(state["ready"]) + [container_id]) if ready?(container_id, token)

        if video?
          check_again_later!(limit: (VIDEO_WAIT / VIDEO_POLL).to_i, wait: VIDEO_POLL,
                             message: "Instagram was still processing the video. Retry in a few minutes.")
        else
          check_again_later!(limit: POLL_ATTEMPTS * [attachments.size, 1].max, wait: POLL_SECONDS,
                             message: "Instagram was still processing the image. Retry in a few minutes.")
        end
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
