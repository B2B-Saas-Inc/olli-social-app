# frozen_string_literal: true

module Social
  module Publishers
    class Twitter < Base
      def publish
        client = ::Twitter::ApiClient.new(@integration)
        body = { text: text }
        body[:media] = { media_ids: [upload_image(client)] } if image

        response = client.post("tweets", body: body)
        id = required(response.dig("data", "id"), "post id")

        { id: id, url: "https://x.com/#{@account.handle.presence || "i"}/status/#{id}" }
      end

      private

      def upload_image(client)
        response = client.post("media/upload", body: {
                                 media: Base64.strict_encode64(image.download),
                                 media_category: image.content_type == "image/gif" ? "tweet_gif" : "tweet_image"
                               })
        required(response.dig("data", "id") || response["id"], "image id")
      end
    end
  end
end
