# frozen_string_literal: true

module Social
  module Publishers
    class Bluesky < Base
      OAuth = ::Bluesky::OAuthService
      COLLECTION = "app.bsky.feed.post"
      ALPHABET = "234567abcdefghijklmnopqrstuvwxyz"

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
          record["embed"] = { "$type" => "app.bsky.embed.images", "images" => attachments.map { |item| image(item) } } if media
          authorize!
          result = @oauth.signed(:post, rpc("createRecord"), token: @token, type: "application/json", body: address.merge(record: record).to_json)
          confirmed = result["uri"] == uri && result["cid"].present?
        end
        raise PublishError, "Check the Bluesky account: the stored post could not be confirmed." unless confirmed

        { id: uri, url: "https://bsky.app/profile/#{did}/post/#{key}" }
      end

      private

      # Up to four images, each with its description and, once the file has been
      # analysed, its shape so that apps lay it out before it loads.
      def image(item)
        file = item[:blob]
        uploaded = @oauth.signed(:post, rpc("uploadBlob"), token: @token, type: file.content_type, body: file.download).fetch("blob")
        entry = { "image" => uploaded, "alt" => item[:alt] }
        width, height = file.metadata.values_at("width", "height")
        entry["aspectRatio"] = { "width" => width.to_i, "height" => height.to_i } if width.to_i.positive? && height.to_i.positive?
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
        @integration.with_lock do
          pem, refresh = JSON.parse(@integration.refresh_token)
          @oauth = OAuth.new(pem)
          if @integration.token_expires_soon?
            tokens = @oauth.tokens(grant_type: "refresh_token", refresh_token: refresh)
            raise PublishError, OAuth::ERROR unless tokens["sub"] == @account.external_id

            @integration.update!(access_token: tokens.fetch("access_token"), refresh_token: [pem, tokens.fetch("refresh_token")].to_json,
                                 token_expires_at: Integer(tokens.fetch("expires_in")).seconds.from_now)
          end
          @token = @integration.access_token
        end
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
