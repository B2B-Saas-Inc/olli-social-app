# frozen_string_literal: true

module Social
  module Publishers
    # Publishes one post, or a thread: the first post and then each reply under
    # the one before it. The files go on the first post: one video, or images.
    class Twitter < Base
      # X takes 4 MB of JSON per segment, which base64 fills a third faster.
      SEGMENT_BYTES = 2.megabytes
      DEFAULT_CHECK_SECONDS = 5

      def publish
        client = ::Twitter::ApiClient.new(@integration)
        posted = @event.thread_post_ids.dup

        if posted.empty?
          posted << create_post(client, text, media_ids: upload_all(client))
          remember(posted) if replies.any?
        end
        post_replies(client, posted)

        { id: posted.first, url: post_url(posted.first) }
      end

      private

      def replies
        @replies ||= outgoing.replies.map { |reply| ::Mentions::Renderer.text(@event.workspace, reply, "twitter") }
      end

      def post_url(id)
        "https://x.com/#{@account.handle.presence || "i"}/status/#{id}"
      end

      def create_post(client, body_text, media_ids: [], reply_to: nil)
        body = { text: body_text }
        body[:media] = { media_ids: media_ids } if media_ids.any?
        body[:reply] = { in_reply_to_tweet_id: reply_to } if reply_to

        required(client.post("tweets", body: body).dig("data", "id"), "post id")
      end

      def post_replies(client, posted)
        replies.drop(posted.size - 1).each do |reply|
          posted << create_post(client, reply, reply_to: posted.last)
          remember(posted)
        end
      rescue StandardError => e
        raise PublishError, interrupted(posted.size, e)
      end

      # Kept after every post, so that a retry carries on instead of repeating.
      def remember(posted)
        CalendarEvent.where(id: @event.id)
                     .update_all(thread_post_ids: posted, external_post_id: posted.first,
                                 external_post_url: post_url(posted.first), updated_at: Time.current)
      end

      def interrupted(sent, error)
        message = "X accepted #{sent} of #{replies.size + 1} posts in this thread, then stopped: " \
                  "#{ErrorMessage.from(error)}"
        message += " Check the thread before retrying, the next reply may already be live." if error.is_a?(Faraday::TimeoutError)
        "#{message} Retry sends only the rest."
      end

      def upload_all(client)
        return [] unless media
        return [upload_video(client)] if video?

        attachments.map { |item| upload_image(client, item) }
      end

      def upload_image(client, item)
        blob = item[:blob]
        response = client.post("media/upload", body: {
                                 media: Base64.strict_encode64(blob.download),
                                 media_category: blob.content_type == "image/gif" ? "tweet_gif" : "tweet_image"
                               })
        id = required(response.dig("data", "id") || response["id"], "image id")
        describe(client, id, item[:alt])
        id
      end

      # X keeps an image's description apart from the image.
      def describe(client, id, alt)
        return if alt.blank?

        client.post("media/metadata", body: { id: id, metadata: { alt_text: { text: alt } } })
      end

      def upload_video(client)
        started = client.post("media/upload/initialize", body: {
                                media_type: media.content_type, total_bytes: media.byte_size,
                                media_category: "tweet_video"
                              })
        id = required(started.dig("data", "id"), "video id")

        (0...media.byte_size).step(SEGMENT_BYTES).with_index do |first, index|
          last = [first + SEGMENT_BYTES, media.byte_size].min - 1
          client.post("media/upload/#{id}/append",
                      body: { media: Base64.strict_encode64(media_chunk(first, last)), segment_index: index })
        end

        wait_for_processing(client, id, client.post("media/upload/#{id}/finalize"))
        id
      end

      # No processing_info means the video is ready to use.
      def wait_for_processing(client, id, response)
        info = response.dig("data", "processing_info")
        deadline = VIDEO_WAIT.from_now

        while info && info["state"] != "succeeded"
          raise PublishError, info.dig("error", "message") || "X could not process the video." if info["state"] == "failed"
          raise PublishError, "X was still processing the video. Retry in a few minutes." if Time.current > deadline

          sleep(info["check_after_secs"] || DEFAULT_CHECK_SECONDS)
          info = client.get("media/upload", params: { command: "STATUS", media_id: id }).dig("data", "processing_info")
        end
      end
    end
  end
end
