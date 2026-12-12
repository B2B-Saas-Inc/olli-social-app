# frozen_string_literal: true

module Social
  module Publishers
    # Subclasses implement #publish and return { id:, url: }.
    class Base
      MEDIA_URL_LIFETIME = 1.hour
      # How long to wait for a network to process a video. Well inside
      # Social::Dispatcher::STUCK_AFTER, with the upload still to come out of it.
      VIDEO_WAIT = 5.minutes

      def initialize(event)
        @event = event
        @account = event.social_account
        @integration = @account.integration
      end

      private

      # Marks the connection, and tells its people, when Meta no longer takes the
      # token. error_class is what the person then reads on the failed post.
      def reconnect_if_meta_refuses(error_class)
        credentials = [@integration.access_token, @integration.refresh_token]
        yield
      rescue Faraday::Error => e
        raise unless ::Meta::TokenError.invalid_token?(e) &&
                     ::Social::RequireReconnect.call(@integration, credentials: credentials)

        raise error_class
      end

      def state
        @event.publishing_state
      end

      def checkpoint!(changes)
        expected = state
        next_state = expected.merge(changes)
        changed = CalendarEvent.where(id: @event.id, status: :publishing, publishing_state: expected)
                               .update_all(publishing_state: next_state, updated_at: Time.current)
        raise PublishError, "The send has already changed. Check the account." unless changed == 1

        @event.publishing_state = next_state
      end

      # The post's text as this network takes it, with each tag in its format,
      # and on the Free plan Signoff::TEXT at the end.
      def text
        @text ||= Signoff.apply(mentions.text(@account.platform), @event.workspace)
      end

      def mentions
        @mentions ||= ::Mentions::Renderer.new(@event.workspace, outgoing.content)
      end

      # The post's text and replies with its links shortened (ShortLinks::Rewriter).
      def outgoing
        @outgoing ||= ::ShortLinks::Rewriter.new(@event).call
      end

      # The post's files in order, each { blob:, alt: }. Several are always images.
      def attachments
        @attachments ||= @event.media_assets.each_with_index.filter_map do |asset, index|
          next unless asset.file.attached?

          alt = @event.alt_text_for(asset.id) || (@event.publishing_alt_text if index.zero?)
          { blob: asset.file.blob, alt: alt.to_s }
        end
      end

      # The first attached image or video, if any.
      def media
        attachments.first&.dig(:blob)
      end

      # The first file's image description, or nil.
      def alt_text
        attachments.first&.dig(:alt).presence
      end

      # More than one image: a carousel, or the network's multi-image post.
      def several?
        attachments.size > 1
      end

      def video?
        MediaRules.video?(media)
      end

      # A short-lived link the network can fetch the file from.
      def media_url(blob = media)
        ActiveStorage::Current.url_options ||= Rails.application.config.action_mailer.default_url_options
        blob.url(expires_in: MEDIA_URL_LIFETIME)
      end

      # One slice of the file, so that a large video is never held whole.
      def media_chunk(first, last)
        media.service.download_chunk(media.key, first..last)
      end

      # The network is still preparing the post: count the check and have the
      # job run again after `wait` (NotReady), so no worker sleeps on it. After
      # `limit` checks the send fails with `message`.
      def check_again_later!(limit:, wait:, message:)
        checks = state["ready_checks"].to_i + 1
        raise PublishError, message if checks >= limit

        checkpoint!("ready_checks" => checks)
        raise NotReady, wait
      end

      # Asks until the block answers true, or gives up after VIDEO_WAIT.
      def wait_for_video(network, every:)
        (VIDEO_WAIT / every).to_i.times do
          return if yield

          sleep(every)
        end
        raise PublishError, "#{network} was still processing the video. Retry in a few minutes."
      end

      def required(value, what)
        value.presence || raise(PublishError, "The network accepted the request but returned no #{what}.")
      end
    end
  end
end
