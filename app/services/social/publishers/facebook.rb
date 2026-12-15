# frozen_string_literal: true

module Social
  module Publishers
    # Facebook Pages only: Meta's API cannot post to a personal profile. Several
    # images go up as unpublished photos, then one feed post attaches them all.
    class Facebook < Base
      # Facebook answers once it has fetched the video.
      VIDEO_TIMEOUT = 5.minutes

      def publish
        response = reconnect_if_meta_refuses(::Meta::ReconnectRequiredError) { send_post }
        id = required(response["post_id"] || response["id"], "post id")

        { id: id, url: video? ? "https://www.facebook.com/#{@account.external_id}/videos/#{id}" : "https://www.facebook.com/#{id}" }
      end

      private

      def send_post
        return publish_text unless media
        return publish_photos if several?

        video? ? publish_video : publish_photo
      end

      def publish_text
        Social::Http.post(endpoint("feed"), message: text, access_token: @account.publishing_token)
      end

      def publish_photo
        Social::Http.post(endpoint("photos"), photo(attachments.first).merge(caption: text))
      end

      # attached_media[n] must be sent as an indexed list of JSON objects.
      def publish_photos
        attached = attachments.each_with_index.to_h do |item, index|
          id = required(Social::Http.post(endpoint("photos"), photo(item).merge(published: false))["id"], "photo id")
          ["attached_media[#{index}]", { media_fbid: id }.to_json]
        end
        Social::Http.post(endpoint("feed"), { message: text, access_token: @account.publishing_token }.merge(attached))
      end

      def photo(item)
        params = { url: media_url(item[:blob]), access_token: @account.publishing_token }
        params[:alt_text_custom] = item[:alt] if item[:alt].present?
        params
      end

      def publish_video
        url = endpoint("videos").sub("//graph.facebook.com", "//graph-video.facebook.com")
        Social::Http.post_and_wait(url, { file_url: media_url, description: text, access_token: @account.publishing_token },
                                   timeout: VIDEO_TIMEOUT)
      end

      def endpoint(edge)
        "#{Meta::OAuthService.graph_url}/#{@account.external_id}/#{edge}"
      end
    end
  end
end
