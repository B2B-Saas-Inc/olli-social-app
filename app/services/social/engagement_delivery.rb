# frozen_string_literal: true

module Social
  # Likes, comments on or reposts one post as one connected account. Returns
  # the network's id for what it created, the proof that it happened. Used for
  # scheduled engagements and for a member's one-click amplification.
  class EngagementDelivery
    def initialize(actor:, post:, kind:, body: nil)
      @actor = actor
      @post = post
      @kind = kind
      @body = body
    end

    def call
      case @actor.platform
      when "linkedin" then linkedin
      when "twitter" then twitter
      when "threads" then threads
      when "bluesky" then bluesky
      when "facebook", "instagram"
        token = @actor.platform == "instagram" ? ::Instagram::ConnectionToken.call(@actor.integration) : @actor.publishing_token
        Http.post("#{::Meta::OAuthService.graph_url}/#{ERB::Util.url_encode(@post)}/comments", message: @body, access_token: token).fetch("id")
      else raise PublishError, "Unsupported network"
      end
    end

    private

    # Reactions answer with the reaction's id in the body; comments and posts
    # put theirs in x-restli-id, which the client copies into "id".
    def linkedin
      client = ::Linkedin::ApiClient.new(@actor.integration)
      type = @actor.account_type == "organization" ? "organization" : "person"
      urn = "urn:li:#{type}:#{@actor.external_id}"
      result = case @kind
               when "like"
                 client.post("/rest/reactions?actor=#{ERB::Util.url_encode(urn)}", body: { root: @post, reactionType: "LIKE" })
               when "comment"
                 client.post("/rest/socialActions/#{ERB::Util.url_encode(@post)}/comments",
                             body: { actor: urn, object: @post, message: { text: @body } })
               when "repost"
                 body = {
                   author: urn, visibility: "PUBLIC", lifecycleState: "PUBLISHED",
                   commentary: ::Linkedin::PostService.escape_commentary(@body.to_s),
                   distribution: { feedDistribution: "MAIN_FEED", targetEntities: [], thirdPartyDistributionChannels: [] },
                   reshareContext: { parent: @post }
                 }
                 client.post("/rest/posts", body: body)
               else raise PublishError, "Unsupported action"
               end
      result["id"].presence || result["commentUrn"].presence || raise(PublishError, "LinkedIn did not confirm the #{@kind}")
    end

    def twitter
      client = ::Twitter::ApiClient.new(@actor.integration)
      if @kind == "comment"
        client.post("tweets", body: { text: @body, reply: { in_reply_to_tweet_id: @post } }).fetch("data").fetch("id")
      elsif @body.present?
        client.post("tweets", body: { text: @body, quote_tweet_id: @post }).fetch("data").fetch("id")
      else
        # X returns no id for a repost, only the reposted post's.
        result = client.post("users/#{ERB::Util.url_encode(@actor.external_id)}/retweets", body: { tweet_id: @post })
        raise PublishError, "Repost not confirmed" unless result.dig("data", "retweeted") == true

        "retweeted:#{result.dig("data", "rest_id").presence || @post}"
      end
    end

    # Threads can repost through the API; it cannot like, and replies need
    # permissions and ownership Olli does not have.
    def threads
      raise PublishError, "Threads only supports reposts" unless @kind == "repost"

      Http.post("#{::Threads::OAuthService::API}/#{ERB::Util.url_encode(@post)}/repost",
                access_token: @actor.integration.access_token).fetch("id")
    end

    def bluesky
      did = @actor.external_id
      pds, = ::Bluesky::OAuthService.discover(did)
      session = ::Bluesky::Session.new(@actor.integration, did).connect!
      subject = ::Bluesky::Posts.find(@post)
      collection, record = case @kind
                           when "like" then ["app.bsky.feed.like", { subject: subject.slice(:uri, :cid) }]
                           when "repost" then ["app.bsky.feed.repost", { subject: subject.slice(:uri, :cid) }]
                           when "comment"
                             ["app.bsky.feed.post", { text: @body.to_s, reply: { root: subject[:root], parent: subject.slice(:uri, :cid) } }]
                           else raise PublishError, "Unsupported action"
                           end
      record = { "$type" => collection, createdAt: Time.current.utc.iso8601(3) }.merge(record)
      body = { repo: did, collection: collection, record: record }.to_json
      result = session.oauth.signed(:post, "#{pds}/xrpc/com.atproto.repo.createRecord", token: session.token, type: "application/json",
                                                                                        body: body)
      result&.fetch("uri", nil).presence || raise(PublishError, "Bluesky did not confirm the #{@kind}")
    end
  end
end
