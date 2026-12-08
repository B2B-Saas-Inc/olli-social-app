# frozen_string_literal: true

module Social
  module Publishers
    class Youtube < Base
      OAuth = ::Youtube::OAuthService
      UPLOAD = "https://www.googleapis.com/upload/youtube/v3"
      CHUNK = 8.megabytes
      WARNING = "Custom thumbnail not applied. Check the image and channel eligibility."

      def publish
        authorize!
        validate_metadata!
        id = state["video_id"] || upload
        changes = { "video_id" => id, "processing" => "Processing on YouTube", "poll_started" => Time.current.iso8601 }
        next_state = state.except("upload_session").merge(changes)
        updated = CalendarEvent.where(id: @event.id, status: :publishing, publishing_state: state)
                               .update_all(status: :processing, external_post_id: id, external_post_url: "https://www.youtube.com/watch?v=#{id}",
                                           publishing_state: next_state, updated_at: Time.current)
        raise PublishError, "The YouTube upload changed. Check the channel." unless updated == 1

        @event.reload
        YoutubeProcessingJob.perform_later(@event.id)
        nil
      rescue Faraday::Error, JSON::ParserError
        raise PublishError, "YouTube upload interrupted. Retry to check the same upload session.", cause: nil
      end

      def poll
        authorize!
        id = state.fetch("video_id")
        query = { id: id, part: "status,processingDetails,snippet" }
        result = Http.parse(@http.get("#{OAuth::API}/videos", query)).fetch("items").first
        unless result && result["id"] == id && result.dig("snippet", "channelId") == @account.external_id
          raise PublishError, "YouTube did not confirm this video on the selected channel."
        end

        uploaded = result.dig("status", "uploadStatus")
        processing = result.dig("processingDetails", "processingStatus")
        if %w[deleted rejected failed].include?(uploaded) || %w[failed terminated].include?(processing)
          raise PublishError, "YouTube rejected or removed the video. Check its status on the channel."
        end

        if uploaded != "processed" && processing != "succeeded"
          if Time.iso8601(state.fetch("poll_started")) < 1.day.ago
            raise PublishError,
                  "Processing is not confirmed. Retry to check the existing video."
          end

          return
        end
        actual = result.dig("status", "privacyStatus")
        unless %w[private unlisted public].include?(actual)
          raise PublishError, "YouTube did not confirm visibility. Retry to check the existing video."
        end

        thumbnail = apply_thumbnail if @event.youtube_options["thumbnail_asset_id"].present?
        confirmed = state.merge("actual_visibility" => actual, "processing" => "Processed", "thumbnail" => thumbnail)
        changed = CalendarEvent.where(id: @event.id, status: :processing, publishing_state: state)
                               .update_all(status: :published, publishing_state: confirmed, published_at: Time.current,
                                           updated_at: Time.current, publish_error: nil)
        Webhooks::Emitter.post_event("post.published", @event) if changed == 1
        BroadcastService.announce_activity(workspace_id: @event.workspace_id, event_type: "calendar_event_updated", id: @event.id)
      rescue Faraday::Error, JSON::ParserError
        raise PublishError, "Could not confirm YouTube processing. Retry to check the existing video.", cause: nil
      end

      def retry_thumbnail
        authorize!
        raise PublishError, "No failed thumbnail to retry." unless @event.status_published? && state["video_id"] && state["thumbnail"] == WARNING

        outcome = apply_thumbnail
        CalendarEvent.where(id: @event.id, status: :published, publishing_state: state).update_all(
          publishing_state: state.merge("thumbnail" => outcome), updated_at: Time.current
        )
      end

      private

      def authorize!
        @account.reload
        ok = @account.connected? && @account.usable_by?(@event.user) && !@event.workspace.suspended? &&
             CompanyPages.new(@event.workspace).destination?(@account) &&
             OAuth.approved?(@event.workspace_id, @account.external_id) && @integration.reload.platform_settings["channel_id"] == @account.external_id
        raise PublishError, OAuth::ERROR unless ok

        token = OAuth.access_token(@integration)
        raise PublishError, OAuth::ERROR unless OAuth.channel(token)["id"] == @account.external_id

        @http = Http.connection(headers: { "Authorization" => "Bearer #{token}" })
      end

      def validate_metadata!
        visibility = @event.youtube_options.fetch("visibility", "private")
        raise PublishError, "YouTube visibility is not approved for this channel." unless OAuth.visibilities(@account).include?(visibility)
      end

      def cipher
        key = Rails.application.key_generator.generate_key("youtube-upload-session", 32)
        ActiveSupport::MessageEncryptor.new(key, cipher: "aes-256-gcm")
      end

      def upload
        raise PublishError, "The video file changed during upload. Create a new post." if state["blob_id"] && state["blob_id"] != media.id

        size = media.byte_size
        raise PublishError, "The YouTube video is empty." unless size.positive?

        if state["upload_session"]
          url = cipher.decrypt_and_verify(state.fetch("upload_session"), purpose: @event.id)
          response = @http.put(url, "", "Content-Range" => "bytes */#{size}", "Content-Length" => "0")
          return video_id(response) if [200, 201].include?(response.status)

          offset = confirmed_offset(response, size)
        else
          url = start_session
          checkpoint!("upload_session" => cipher.encrypt_and_sign(url, purpose: @event.id), "blob_id" => media.id)
          offset = 0
        end
        while offset < size
          unless @event.reload.status_publishing? && @account.reload.connected? && media.id == state["blob_id"]
            raise PublishError,
                  "Upload interrupted. Retry to resume the same session."
          end

          last = [offset + CHUNK, size].min - 1
          response = @http.put(url, media_chunk(offset, last), "Content-Range" => "bytes #{offset}-#{last}/#{size}",
                                                               "Content-Type" => media.content_type)
          return video_id(response) if [200, 201].include?(response.status)

          next_offset = confirmed_offset(response, size)
          raise PublishError, "YouTube did not confirm this chunk. Retry to check the session." unless ((offset + 1)..(last + 1)).cover?(next_offset)

          offset = next_offset
        end
        raise PublishError, "YouTube did not confirm the video ID. Check the existing upload."
      end

      def start_session
        options = @event.youtube_options
        payload = { snippet: { title: @event.title, description: text, categoryId: "22" },
                    status: { privacyStatus: options.fetch("visibility", "private"), selfDeclaredMadeForKids: options.fetch("made_for_kids") } }
        response = @http.post("#{UPLOAD}/videos?uploadType=resumable&part=snippet,status", payload.to_json,
                              "Content-Type" => "application/json", "X-Upload-Content-Type" => media.content_type,
                              "X-Upload-Content-Length" => media.byte_size.to_s)
        url = response.headers["location"].to_s
        raise PublishError, "YouTube did not issue a valid upload session." unless url.match?(%r{\Ahttps://www\.googleapis\.com/upload/youtube/v3/videos\?[^#\s]+\z})

        url
      end

      def confirmed_offset(response, size)
        raise PublishError, "YouTube did not confirm the upload offset." unless response.status == 308
        return 0 if response.headers["range"].blank?

        match = /\Abytes=0-(\d+)\z/.match(response.headers["range"])
        raise PublishError, "YouTube returned an invalid upload offset." unless match && match[1].to_i < size

        match[1].to_i + 1
      end

      def video_id(response)
        id = Http.parse(response)["id"].to_s
        raise PublishError, "YouTube did not confirm a video ID. Check the existing upload." unless id.match?(/\A[\w-]{11}\z/)

        checkpoint!("video_id" => id)
        id
      end

      def apply_thumbnail
        blob = @event.workspace.assets.find_by(id: @event.youtube_options["thumbnail_asset_id"])&.file&.blob
        return WARNING unless blob && %w[image/jpeg image/png].include?(blob.content_type) && blob.byte_size <= 2.megabytes

        response = @http.post("#{UPLOAD}/thumbnails/set?videoId=#{state.fetch("video_id")}&uploadType=media", blob.download,
                              "Content-Type" => blob.content_type)
        Http.parse(response)["items"].present? ? "Applied" : WARNING
      rescue Faraday::Error, JSON::ParserError, ActiveStorage::FileNotFoundError
        WARNING
      end
    end
  end
end
