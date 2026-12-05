# frozen_string_literal: true

module Social
  module Publishers
    # Facebook Pages only: Meta's API cannot post to a personal profile.
    class Facebook < Base
      def publish
        response = reconnect_if_meta_refuses(::Meta::ReconnectRequiredError) do
          image ? publish_photo : publish_text
        end
        id = required(response["post_id"] || response["id"], "post id")

        { id: id, url: "https://www.facebook.com/#{id}" }
      end

      private

      def publish_text
        Social::Http.post(endpoint("feed"), message: text, access_token: @account.publishing_token)
      end

      def publish_photo
        Social::Http.post(endpoint("photos"), url: image_url, caption: text, access_token: @account.publishing_token)
      end

      def endpoint(edge)
        "#{Meta::OAuthService.graph_url}/#{@account.external_id}/#{edge}"
      end
    end
  end
end
