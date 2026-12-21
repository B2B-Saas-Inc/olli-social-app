# frozen_string_literal: true

module Social
  module Publishers
    class Bluesky < Base
      OAuth = ::Bluesky::OAuthService
      COLLECTION = "app.bsky.feed.post"
      ALPHABET = "234567abcdefghijklmnopqrstuvwxyz"
      # A video goes to Bluesky's video service, which converts it and stores the
      # result on the account's PDS. The job is checked once per run (NotReady).
      VIDEO_SERVICE = "https://video.bsky.app/xrpc"
      VIDEO_POLL = 10.seconds
      VIDEO_UPLOAD_TIMEOUT = 10.minutes
      SERVICE_TOKEN_LIFETIME = 30.minutes
      VIDEO_FAILURES = {
        "validation_failure" => "Bluesky does not accept this video. Check its length, size and format.",
        "encoding_failure" => "Bluesky could not process this video. Try a different export.",
        "pds_upload_unsupported_blob_size" => "Bluesky's server for this account does not take a video this large."
      }.freeze

      def publish
        did = @account.external_id
        authorize!
        @pds, = OAuth.discover(did)
        connect!
        checkpoint!("rkey" => record_key, "created_at" => Time.current.iso8601(6)) unless state["rkey"]
        key = state.fetch("rkey")
        uri = "at://#{did}/#{COLLECTION}/#{key}"
        address = { repo: did, collection: COLLECTION, rkey: key }
        existing = @oauth.signed(:get, rpc("getRecord"), token: @token, query: address)
        if existing
          confirmed = existing["uri"] == uri && existing["cid"].present? && existing.dig("value", "text") == text &&
                      existing.dig("value", "createdAt") == state.fetch("created_at")
        else
          record = { "$type" => COLLECTION, "text" => text, "createdAt" => state.fetch("created_at") }
          links = facets
          record["facets"] = links if links.any?
          record["embed"] = embed if media
          authorize!
          result = @oauth.signed(:post, rpc("createRecord"), token: @token, type: "application/json", body: address.merge(record: record).to_json)
          confirmed = result["uri"] == uri && result["cid"].present?
        end
        raise PublishError, "Check the Bluesky account: the stored post could not be confirmed." unless confirmed

        { id: uri, url: "https://bsky.app/profile/#{did}/post/#{key}" }
      end

      private

      def embed
        return video_embed if video?

        { "$type" => "app.bsky.embed.images", "images" => attachments.map { |item| image(item) } }
      end

      def video_embed
        entry = { "$type" => "app.bsky.embed.video", "video" => state["video_blob"] || processed_video }
        ratio = aspect_ratio(media)
        entry["aspectRatio"] = ratio if ratio
        entry
      end

      # The video's blob once Bluesky has processed it. The job id and the blob
      # are recorded as they arrive, so a run that comes back after NotReady
      # asks about the same job and never uploads the file twice.
      def processed_video
        raise PublishError, "Reconnect this Bluesky account to post video." unless video_permitted?

        job = state["video_job_id"] || upload_video
        status = video_job(job)
        blob = status["blob"]
        if blob.blank?
          raise PublishError, video_failure(status) if status["state"] == "JOB_STATE_FAILED"

          check_again_later!(limit: (VIDEO_WAIT / VIDEO_POLL).to_i, wait: VIDEO_POLL,
                             message: "Bluesky was still processing the video. Retry in a few minutes.")
        end
        checkpoint!("video_blob" => blob)
        blob
      end

      def video_failure(status)
        VIDEO_FAILURES.fetch(status["failureCode"], "Bluesky could not process this video.")
      end

      def video_permitted?
        (OAuth::VIDEO_SCOPE.split - Array(@integration.scopes)).empty?
      end

      # Sends the file with a token the PDS issues for the video service, and
      # returns the job's id. A video the service already holds answers 409 with
      # that job, which is then the one to follow.
      def upload_video
        raise PublishError, "The video file is empty." unless media.byte_size.positive?

        authorize!
        query = { did: @account.external_id, name: "video.mp4" }
        response = media.open do |file|
          video_connection(timeout: VIDEO_UPLOAD_TIMEOUT, "Content-Type" => "video/mp4", "Content-Length" => media.byte_size.to_s)
            .post("#{VIDEO_SERVICE}/app.bsky.video.uploadVideo", file) { |request| request.params.update(query) }
        end
        job = job_in(Social::Http.parse(response))
        checkpoint!("video_job_id" => required(job["jobId"], "video job ID"))
        job["jobId"]
      rescue Faraday::ConflictError => e
        existing = job_in(parse_body(e.response_body))
        raise PublishError, "Bluesky could not take the video. Try again." if existing["jobId"].blank?

        checkpoint!("video_job_id" => existing["jobId"])
        existing["jobId"]
      rescue Faraday::Error, JSON::ParserError
        raise PublishError, "Bluesky could not take the video. Try again.", cause: nil
      end

      def video_job(id)
        job_in(Social::Http.parse(Social::Http.connection.get("#{VIDEO_SERVICE}/app.bsky.video.getJobStatus", jobId: id)))
      rescue Faraday::ClientError => e
        # A video processed before answers with an error that still carries its blob.
        known = job_in(parse_body(e.response_body))
        return known if known["blob"].present?

        raise PublishError, "Could not check the video with Bluesky. Retry.", cause: nil
      rescue Faraday::Error, JSON::ParserError
        raise PublishError, "Could not check the video with Bluesky. Retry.", cause: nil
      end

      # The video service answers with the job itself, or wrapped in jobStatus.
      def job_in(body)
        body.is_a?(Hash) ? (body["jobStatus"] || body) : {}
      end

      def parse_body(body)
        JSON.parse(body.to_s)
      rescue JSON::ParserError
        {}
      end

      def video_connection(timeout:, **headers)
        Social::Http.connection(headers: headers.transform_keys(&:to_s).merge("Authorization" => "Bearer #{service_token}"), timeout: timeout)
      end

      # Lets the video service act for this account: addressed to the PDS and good for
      # blob uploads only.
      def service_token
        query = { aud: "did:web:#{URI(@pds).host}", lxm: "com.atproto.repo.uploadBlob", exp: (Time.current + SERVICE_TOKEN_LIFETIME).to_i }
        required(@oauth.signed(:get, "#{@pds}/xrpc/com.atproto.server.getServiceAuth", token: @token, query: query)&.dig("token"), "service token")
      end

      def aspect_ratio(file)
        width, height = file.metadata.values_at("width", "height")
        { "width" => width.to_i, "height" => height.to_i } if width.to_i.positive? && height.to_i.positive?
      end

      # Up to four images, each with its description and, once the file has been
      # analysed, its shape so that apps lay it out before it loads.
      def image(item)
        file = item[:blob]
        uploaded = @oauth.signed(:post, rpc("uploadBlob"), token: @token, type: file.content_type, body: file.download).fetch("blob")
        entry = { "image" => uploaded, "alt" => item[:alt] }
        ratio = aspect_ratio(file)
        entry["aspectRatio"] = ratio if ratio
        entry
      end

      def authorize!
        @account.reload
        ok = !@event.workspace.suspended? && @account.connected? && @account.usable_by?(@event.user) &&
             CompanyPages.new(@event.workspace).destination?(@account) &&
             @integration.reload.platform_settings["did"] == @account.external_id
        raise PublishError, "This Bluesky account is no longer available for this post." unless ok
      end

      def connect!
        session = ::Bluesky::Session.new(@integration, @account.external_id).connect!
        @oauth = session.oauth
        @token = session.token
      end

      def rpc(method)
        "#{@pds}/xrpc/com.atproto.repo.#{method}"
      end

      def record_key
        value = ((Time.current.to_r * 1_000_000).to_i << 10) | SecureRandom.random_number(1024)
        13.times.map { |n| ALPHABET[(value >> (5 * n)) & 31] }.reverse.join
      end

      def facets
        (mentions.bluesky[:facets] + links).sort_by { |facet| facet.dig(:index, :byteStart) }
      end

      def links
        text.to_enum(:scan, %r{https?://[^\s<>]+}i).filter_map do
          match = Regexp.last_match
          link = match[0].sub(/[.,;:!?]+\z/, "")
          next if URI.parse(link).host.blank?

          first = match.pre_match.bytesize
          { index: { byteStart: first, byteEnd: first + link.bytesize }, features: [{ "$type" => "app.bsky.richtext.facet#link", uri: link }] }
        rescue URI::InvalidURIError
          nil
        end
      end
    end
  end
end
