# frozen_string_literal: true

module Social
  module Publishers
    class Linkedin < Base
      def publish
        service = ::Linkedin::PostService.new(@integration)
        image_urn = image ? upload_image : nil
        response = service.create_post(text: text, author_urn: author_urn, image_urn: image_urn)
        id = required(response["id"], "post id")

        { id: id, url: "https://www.linkedin.com/feed/update/#{id}/" }
      end

      private

      def author_urn
        kind = @account.account_type == "organization" ? "organization" : "person"
        "urn:li:#{kind}:#{@account.external_id}"
      end

      def upload_image
        upload = ::Linkedin::ApiClient.new(@integration).post(
          "/rest/images?action=initializeUpload",
          body: { initializeUploadRequest: { owner: author_urn } }
        )
        url = required(upload.dig("value", "uploadUrl"), "upload address")

        Social::Http.connection(headers: { "Authorization" => "Bearer #{@integration.reload.access_token}" })
                    .put(url, image.download, "Content-Type" => image.content_type)

        required(upload.dig("value", "image"), "image id")
      end
    end
  end
end
