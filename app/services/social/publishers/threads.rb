# frozen_string_literal: true

module Social
  module Publishers
    class Threads < Base
      READY_CHECKS = 5
      READY_WAIT = 1.minute
      UNCERTAIN = "Threads may have published this post. Check the account; Olli will not send another copy."

      def publish
        authorize_profile!
        return published_result if state["post_id"]

        id = state["container_id"] || create_container
        # The publish request might have succeeded even when its response was lost.
        # Reconcile only: never submit again after the durable reservation.
        if state["publish_attempted"]
          status = get(id, fields: "status")["status"]
          raise PublishError, "Threads confirms publication. Check the profile for the link." if status == "PUBLISHED"

          raise PublishError, UNCERTAIN
        end

        await_ready(id)
        authorize_profile!
        checkpoint!("publish_attempted" => true)
        result = post("#{@account.external_id}/threads_publish", creation_id: id)
        checkpoint!("post_id" => required(result["id"], "post ID"))
        published_result
      rescue Faraday::Error, JSON::ParserError
        message = state["publish_attempted"] ? UNCERTAIN : "Could not reach Threads. Check the connection and retry."
        raise PublishError, message, cause: nil
      end

      private

      def authorize_profile!
        @account.reload
        @integration.reload
        ok = !@event.workspace.suspended? && @account.connected? && @account.usable_by?(@event.user) &&
             @account.external_id == @integration.platform_settings["user_id"] &&
             CompanyPages.new(@event.workspace).destination?(@account)
        raise PublishError, "The Threads profile is no longer available for this post." unless ok
        raise PublishError, "Reconnect this Threads profile before publishing." if @integration.token_expires_at.to_i <= Time.current.to_i
      end

      # Several images become a carousel: a container for each, then a CAROUSEL
      # container that lists them and carries the text.
      def create_container
        payload = if several?
                    { media_type: "CAROUSEL", children: attachments.map { |item| carousel_item(item) }.join(","), text: text }
                  elsif media
                    image(attachments.first).merge(text: text)
                  else
                    { media_type: "TEXT", text: text }
                  end
        id = required(post("#{@account.external_id}/threads", payload)["id"], "container ID")
        checkpoint!("container_id" => id)
        id
      end

      def carousel_item(item)
        required(post("#{@account.external_id}/threads", image(item).merge(is_carousel_item: true))["id"], "container ID")
      end

      def image(item)
        payload = { media_type: "IMAGE", image_url: media_url(item[:blob]) }
        payload[:alt_text] = item[:alt] if item[:alt].present?
        payload
      end

      # One status check per run. While Threads is still preparing the
      # container, the job runs again a minute later instead of sleeping in a
      # worker; after READY_CHECKS checks the send fails.
      def await_ready(id)
        status = get(id, fields: "status")["status"]
        return true if status == "FINISHED"

        unless status == "IN_PROGRESS"
          reason = %w[EXPIRED ERROR].include?(status) ? status : "check account"
          raise PublishError, "Threads container cannot be published (#{reason})."
        end

        check_again_later!(limit: READY_CHECKS, wait: READY_WAIT, message: "Threads is still preparing this container. Retry later.")
      end

      def published_result
        id = state.fetch("post_id")
        url = get(id, fields: "permalink")["permalink"]
        raise PublishError, "Threads published the post; retry to retrieve its link." unless url.to_s.match?(%r{\Ahttps://(?:www\.)?threads\.(?:net|com)/})

        { id: id, url: url }
      end

      def get(path, params)
        Http.get("#{::Threads::OAuthService::API}/#{path}", params.merge(access_token: @integration.access_token))
      end

      def post(path, params)
        Http.post("#{::Threads::OAuthService::API}/#{path}", params.merge(access_token: @integration.access_token))
      end
    end
  end
end
