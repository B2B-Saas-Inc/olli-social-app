# frozen_string_literal: true

module Social
  module Publishers
    # Subclasses implement #publish and return { id:, url: }.
    class Base
      MEDIA_URL_LIFETIME = 1.hour

      def initialize(event)
        @event = event
        @account = event.social_account
        @integration = @account.integration
      end

      private

      def text
        @event.content.to_s
      end

      def image
        @event.media_asset&.file&.blob
      end

      # A short-lived link the network can fetch the image from.
      def image_url
        ActiveStorage::Current.url_options ||= Rails.application.config.action_mailer.default_url_options
        image.url(expires_in: MEDIA_URL_LIFETIME)
      end

      def required(value, what)
        value.presence || raise(PublishError, "The network accepted the request but returned no #{what}.")
      end
    end
  end
end
