# frozen_string_literal: true

module Linkedin
  class PostService
    POSTS_ENDPOINT = "/rest/posts"
    SOCIAL_ACTIONS_ENDPOINT = "/rest/socialActions"
    SHARE_STATISTICS_ENDPOINT = "/rest/organizationalEntityShareStatistics"
    ORG_PAGE_STATISTICS_ENDPOINT = "/rest/organizationPageStatistics"

    # LinkedIn lists a member's own posts only for apps holding this permission,
    # which is closed to new requests. Add it to OAuthService::SCOPES only once
    # LinkedIn has granted it to the app.
    MEMBER_READ_SCOPE = "r_member_social"

    # LinkedIn's "little text" format reserves these in commentary. A "#" that
    # starts a word is left alone so hashtags keep working.
    RESERVED_CHARACTERS = /[|{}@\[\]()<>\\*_~]|#(?![[:word:]])/

    def self.escape_commentary(text)
      text.to_s.gsub(RESERVED_CHARACTERS) { |character| "\\#{character}" }
    end

    def initialize(integration)
      @client = ApiClient.new(integration)
      @integration = integration
    end

    # Create a post on behalf of user or organization
    # commentary: text already in LinkedIn's format, such as one with tags in it
    # (Mentions::Renderer#linkedin_commentary). Otherwise text is escaped.
    # media_ids: two to twenty image URNs for a MultiImage post, each a string or
    # { id:, alt_text: }. image_alt: the description of image_urn.
    def create_post(text:, author_urn:, commentary: nil, visibility: "PUBLIC", media_ids: [], image_urn: nil, video_urn: nil,
                    video_title: nil, image_alt: nil)
      body = {
        author: author_urn,
        commentary: commentary || self.class.escape_commentary(text),
        visibility: visibility,
        distribution: {
          feedDistribution: "MAIN_FEED",
          targetEntities: [],
          thirdPartyDistributionChannels: []
        },
        lifecycleState: "PUBLISHED"
      }

      if video_urn
        body[:content] = { media: { id: video_urn, title: video_title.to_s } }
      elsif image_urn
        body[:content] = { media: { id: image_urn, altText: image_alt.presence }.compact }
      elsif media_ids.any?
        body[:content] = {
          multiImage: {
            images: media_ids.map { |image| image.is_a?(Hash) ? { id: image[:id], altText: image[:alt_text].presence }.compact : { id: image } }
          }
        }
      end

      @client.post(POSTS_ENDPOINT, body: body)
    end

    # Create post for an organization
    def create_organization_post(text:, organization_id:, visibility: "PUBLIC", media_ids: [])
      author_urn = "urn:li:organization:#{organization_id}"
      create_post(text: text, author_urn: author_urn, visibility: visibility, media_ids: media_ids)
    end

    # Create post for the authenticated user
    def create_user_post(text:, visibility: "PUBLIC", media_ids: [])
      linkedin_user_id = @integration.platform_settings&.fetch("linkedin_user_id", nil)
      raise ArgumentError, "LinkedIn user ID not found in integration settings" if linkedin_user_id.blank?

      author_urn = "urn:li:person:#{linkedin_user_id}"
      create_post(text: text, author_urn: author_urn, visibility: visibility, media_ids: media_ids)
    end

    # Fetch posts for an organization
    def fetch_organization_posts(organization_id:, count: 50, start: 0)
      author_urn = "urn:li:organization:#{organization_id}"
      data = @client.get(POSTS_ENDPOINT, params: {
                           author: author_urn,
                           q: "author",
                           count: count,
                           start: start,
                           sortBy: "LAST_MODIFIED"
                         })

      (data["elements"] || []).map { |post| normalize_post(post) }
    end

    # Fetch user's own posts. Empty, without asking LinkedIn, for a connection
    # that was not granted MEMBER_READ_SCOPE.
    def fetch_user_posts(count: 50, start: 0)
      linkedin_user_id = @integration.platform_settings&.fetch("linkedin_user_id", nil)
      return [] if linkedin_user_id.blank?

      unless Array(@integration.scopes).include?(MEMBER_READ_SCOPE)
        Rails.logger.info("[Linkedin::PostService] Not fetching member posts for integration " \
                          "#{@integration.id}: #{MEMBER_READ_SCOPE} not granted")
        return []
      end

      author_urn = "urn:li:person:#{linkedin_user_id}"
      data = @client.get(POSTS_ENDPOINT, params: {
                           author: author_urn,
                           q: "author",
                           count: count,
                           start: start,
                           sortBy: "LAST_MODIFIED"
                         })

      (data["elements"] || []).map { |post| normalize_post(post) }
    end

    # Fetch aggregate analytics for an organization.
    # Returns total impressions, likes, comments, shares, clicks across ALL org posts.
    def fetch_analytics(organization_id: nil)
      return {} unless organization_id

      data = @client.get(SHARE_STATISTICS_ENDPOINT, params: {
                           q: "organizationalEntity",
                           organizationalEntity: "urn:li:organization:#{organization_id}"
                         })

      elements = data["elements"] || []
      return {} if elements.empty?

      stats = elements.first&.dig("totalShareStatistics") || {}

      {
        total_impressions: stats["impressionCount"].to_i,
        total_unique_impressions: stats["uniqueImpressionsCount"].to_i,
        total_likes: stats["likeCount"].to_i,
        total_comments: stats["commentCount"].to_i,
        total_shares: stats["shareCount"].to_i,
        total_clicks: stats["clickCount"].to_i,
        total_engagement: stats["engagement"].to_f
      }
    end

    # Fetch metrics for a single post by its URN/ID.
    #
    # author_type: "organization" or "personal" — determines which LinkedIn API
    # to use for impression/click data.  The previous implementation tried to
    # infer this from the URN string (post_urn.include?("organization")), but
    # LinkedIn post URNs are always "urn:li:share:..." or "urn:li:ugcPost:..."
    # regardless of whether the author is a person or an organization, so the
    # check never matched and organization posts always fell through to the
    # personal branch, returning 0 impressions.
    #
    # For organization posts: per-share filtering on
    # organizationalEntityShareStatistics returns 400 in the current REST API
    # version, so per-post org impressions are not available. The sync job uses
    # aggregate org stats instead and distributes them proportionally.
    #
    # Failures are handed back rather than reported here, so the caller can
    # report each cause once per run: :exception when the whole fetch failed,
    # :impressions_error when only the impression and click counts did.
    def fetch_post_metrics(post_urn, author_type: nil)
      encoded_urn = ERB::Util.url_encode(post_urn)

      data = @client.get("#{SOCIAL_ACTIONS_ENDPOINT}/#{encoded_urn}")

      likes = data.dig("likesSummary", "totalLikes").to_i
      comments = data.dig("commentsSummary", "totalFirstLevelComments").to_i
      shares = data.dig("sharesSummary", "totalShares").to_i

      impressions = 0
      clicks = 0
      impressions_error = nil

      if author_type == "organization"
        # Organization posts: per-share statistics are not available in the
        # current LinkedIn REST API (returns 400). Impressions and clicks for
        # org posts are populated separately by the sync job using aggregate
        # organization statistics. Return 0 here — the sync job will overwrite
        # with the distributed aggregate values.
        Rails.logger.debug { "[Linkedin::PostService] Skipping per-post org impressions for #{post_urn} (handled by aggregate sync)" }
      else
        # Personal posts: use memberCreatorPostAnalytics via MemberAnalyticsService
        member_service = MemberAnalyticsService.new(@integration)
        member_stats = member_service.fetch_post_impressions([post_urn]) { |error| impressions_error = error }
        if member_stats[post_urn]
          impressions = member_stats[post_urn][:impressions]
          clicks = member_stats[post_urn][:clicks]
        end
      end

      data = { impressions: impressions, likes: likes, comments: comments, shares: shares, clicks: clicks }
      { success: true, data: data, impressions_error: impressions_error }
    rescue Faraday::ResourceNotFound
      { success: false, error: "Post not found" }
    rescue Faraday::TooManyRequestsError
      raise # Let caller handle rate limiting
    rescue StandardError => e
      Rails.logger.error("[Linkedin::PostService] Error fetching metrics for #{post_urn}: #{e.class}: #{e.message}")
      { success: false, error: e.message, exception: e }
    end

    # Fetch share statistics for a single post within an organization
    def fetch_single_post_statistics(share_urn, organization_id)
      data = @client.get(SHARE_STATISTICS_ENDPOINT, params: {
                           q: "organizationalEntity",
                           organizationalEntity: "urn:li:organization:#{organization_id}",
                           shares: "List(#{share_urn})"
                         })

      element = (data["elements"] || []).first
      stats = element&.dig("totalShareStatistics") || {}

      {
        impressions: stats["impressionCount"].to_i,
        clicks: stats["clickCount"].to_i
      }
    rescue StandardError => e
      Rails.logger.warn("[Linkedin::PostService] Could not fetch share statistics: #{e.message}")
      { impressions: 0, clicks: 0 }
    end

    private

    def normalize_post(post)
      # The /rest/posts API returns a different structure than ugcPosts
      {
        id: post["id"], # e.g. "urn:li:share:7000000000" or "urn:li:ugcPost:7000000000"
        urn: post["id"],
        author: post["author"],
        text: post["commentary"],
        created_at: post["createdAt"] ? Time.at(post["createdAt"] / 1000) : nil,
        lifecycle_state: post["lifecycleState"],
        visibility: post["visibility"]
      }
    end

    def normalize_analytics(data)
      elements = data["elements"] || []

      {
        total_shares: elements.sum { |e| e.dig("totalShareStatistics", "shareCount") || 0 },
        total_clicks: elements.sum { |e| e.dig("totalShareStatistics", "clickCount") || 0 },
        total_impressions: elements.sum { |e| e.dig("totalShareStatistics", "impressionCount") || 0 },
        total_likes: elements.sum { |e| e.dig("totalShareStatistics", "likeCount") || 0 },
        total_comments: elements.sum { |e| e.dig("totalShareStatistics", "commentCount") || 0 },
        total_engagement: elements.sum { |e| e.dig("totalShareStatistics", "engagement") || 0.0 },
        daily: elements.map do |e|
          {
            date: e.dig("timeRange", "start") ? Time.at(e.dig("timeRange", "start") / 1000).to_date.to_s : nil,
            shares: e.dig("totalShareStatistics", "shareCount") || 0,
            clicks: e.dig("totalShareStatistics", "clickCount") || 0,
            impressions: e.dig("totalShareStatistics", "impressionCount") || 0,
            likes: e.dig("totalShareStatistics", "likeCount") || 0,
            comments: e.dig("totalShareStatistics", "commentCount") || 0
          }
        end
      }
    end
  end
end
