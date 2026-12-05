# frozen_string_literal: true

module Social
  class EngagementDelivery
    def initialize(action)
      @action = action
      @actor = action.actor
      @post = action.calendar_event.external_post_id
    end

    def call
      case @actor.platform
      when "linkedin" then linkedin
      when "twitter" then twitter
      when "facebook", "instagram"
        token = @actor.platform == "instagram" ? ::Instagram::ConnectionToken.call(@actor.integration) : @actor.publishing_token
        Http.post("#{::Meta::OAuthService.graph_url}/#{ERB::Util.url_encode(@post)}/comments", message: @action.body, access_token: token).fetch("id")
      else raise PublishError, "Unsupported network"
      end
    end

    private

    def linkedin
      client = ::Linkedin::ApiClient.new(@actor.integration)
      type = @actor.account_type == "organization" ? "organization" : "person"
      urn = "urn:li:#{type}:#{@actor.external_id}"
      case @action.kind
      when "like"
        client.post("/rest/reactions?actor=#{ERB::Util.url_encode(urn)}", body: { root: @post, reactionType: "LIKE" })
      when "comment"
        client.post("/rest/socialActions/#{ERB::Util.url_encode(@post)}/comments",
                    body: { actor: urn, object: @post, message: { text: @action.body } })
      when "repost"
        body = {
          author: urn, visibility: "PUBLIC", lifecycleState: "PUBLISHED",
          commentary: ::Linkedin::PostService.escape_commentary(@action.body),
          distribution: { feedDistribution: "MAIN_FEED", targetEntities: [], thirdPartyDistributionChannels: [] },
          reshareContext: { parent: @post }
        }
        client.post("/rest/posts", body: body)
      end
    end

    def twitter
      client = ::Twitter::ApiClient.new(@actor.integration)
      if @action.kind == "comment"
        client.post("tweets", body: { text: @action.body, reply: { in_reply_to_tweet_id: @post } }).fetch("data").fetch("id")
      elsif @action.body.present?
        client.post("tweets", body: { text: @action.body, quote_tweet_id: @post }).fetch("data").fetch("id")
      else
        result = client.post("users/#{ERB::Util.url_encode(@actor.external_id)}/retweets", body: { tweet_id: @post })
        raise PublishError, "Repost not confirmed" unless result.dig("data", "retweeted") == true
      end
    end
  end
end
