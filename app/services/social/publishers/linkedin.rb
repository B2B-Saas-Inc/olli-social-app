# frozen_string_literal: true

module Social
  module Publishers
    class Linkedin < Base
      VIDEO_POLL = 10.seconds

      def publish
        service = ::Linkedin::PostService.new(@integration)
        commentary = Signoff.apply(mentions.linkedin_commentary, @event.workspace)
        response = service.create_post(text: text, commentary: commentary, author_urn: author_urn, **attachment)
        id = required(response["id"], "post id")

        { id: id, url: "https://www.linkedin.com/feed/update/#{id}/" }
      end

      private

      def author_urn
        kind = @account.account_type == "organization" ? "organization" : "person"
        "urn:li:#{kind}:#{@account.external_id}"
      end

      def attachment
        return {} unless media
        return { media_ids: attachments.map { |item| { id: upload_image(item[:blob]), alt_text: item[:alt] } } } if several?
        return { image_urn: upload_image(media), image_alt: alt_text } unless video?

        { video_urn: upload_video, video_title: @event.media_asset.name }
      end

      # LinkedIn names the byte range of each part and wants the ETags back in
      # the same order.
      def upload_video
        client = ::Linkedin::ApiClient.new(@integration)
        started = client.post("/rest/videos?action=initializeUpload", body: {
                                initializeUploadRequest: { owner: author_urn, fileSizeBytes: media.byte_size,
                                                           uploadCaptions: false, uploadThumbnail: false }
                              })["value"] || {}
        urn = required(started["video"], "video id")
        parts = required(started["uploadInstructions"], "upload address").map { |part| upload_part(part) }

        client.post("/rest/videos?action=finalizeUpload", body: {
                      finalizeUploadRequest: { video: urn, uploadToken: started["uploadToken"].to_s, uploadedPartIds: parts }
                    })
        wait_until_available(client, urn)
        urn
      end

      def upload_part(part)
        response = Social::Http.connection.put(part.fetch("uploadUrl"),
                                               media_chunk(part.fetch("firstByte"), part.fetch("lastByte")),
                                               "Content-Type" => "application/octet-stream")
        required(response.headers["etag"], "video part id")
      end

      def wait_until_available(client, urn)
        wait_for_video("LinkedIn", every: VIDEO_POLL) do
          video = client.get("/rest/videos/#{ERB::Util.url_encode(urn)}")
          raise PublishError, processing_failure(video) if video["status"] == "PROCESSING_FAILED"

          video["status"] == "AVAILABLE"
        end
      end

      def processing_failure(video)
        video["processingFailureReason"].presence || "LinkedIn could not process the video."
      end

      def upload_image(blob)
        upload = ::Linkedin::ApiClient.new(@integration).post(
          "/rest/images?action=initializeUpload",
          body: { initializeUploadRequest: { owner: author_urn } }
        )
        url = required(upload.dig("value", "uploadUrl"), "upload address")

        Social::Http.connection(headers: { "Authorization" => "Bearer #{@integration.reload.access_token}" })
                    .put(url, blob.download, "Content-Type" => blob.content_type)

        required(upload.dig("value", "image"), "image id")
      end
    end
  end
end
