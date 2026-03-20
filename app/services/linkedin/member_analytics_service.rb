# frozen_string_literal: true
module Linkedin
  # Fetches personal member analytics using the memberCreatorPostAnalytics API
  # (requires r_member_postAnalytics scope, which is already requested in oauth_service.rb)
  class MemberAnalyticsService
    MEMBER_POST_ANALYTICS_ENDPOINT = "/rest/memberCreatorPostAnalytics"
    MEMBER_NETWORK_INFO_ENDPOINT = "/rest/memberNetworkInfo"

    def initialize(integration)
      @client = ApiClient.new(integration)
      @integration = integration
    end

    # Fetch aggregate analytics for a member's posts over a date range
    # Returns: { total_impressions, unique_impressions, likes, comments, shares, clicks, engagement }
    def fetch_member_post_analytics(start_date: 30.days.ago, end_date: Time.current)
      linkedin_member_id = @integration.platform_settings&.fetch("linkedin_user_id", nil)
      return {} if linkedin_member_id.blank?

      member_urn = "urn:li:member:#{linkedin_member_id}"

      data = @client.get(MEMBER_POST_ANALYTICS_ENDPOINT, params: {
        q: "memberCreator",
        memberCreator: member_urn,
        "timeIntervals.timeGranularityType": "DAY",
        "timeIntervals.start": (start_date.to_i * 1000).to_s,
        "timeIntervals.end": (end_date.to_i * 1000).to_s
      })

      elements = data["elements"] || []

      aggregate = elements.each_with_object(
        impressionCount: 0,
        uniqueImpressionsCount: 0,
        likeCount: 0,
        commentCount: 0,
        shareCount: 0,
        clickCount: 0,
        engagement: 0.0
      ) do |el, acc|
        acc[:impressionCount]       += el["impressionCount"].to_i
        acc[:uniqueImpressionsCount] += el["uniqueImpressionsCount"].to_i
        acc[:likeCount]             += el["likeCount"].to_i
        acc[:commentCount]          += el["commentCount"].to_i
        acc[:shareCount]            += el["shareCount"].to_i
        acc[:clickCount]            += el["clickCount"].to_i
      end

      total_engagement = aggregate[:likeCount] + aggregate[:commentCount] + aggregate[:shareCount]
      aggregate[:engagement] = aggregate[:impressionCount] > 0 ?
        (total_engagement.to_f / aggregate[:impressionCount] * 100).round(4) : 0.0

      {
        total_impressions: aggregate[:impressionCount],
        unique_impressions: aggregate[:uniqueImpressionsCount],
        total_likes: aggregate[:likeCount],
        total_comments: aggregate[:commentCount],
        total_shares: aggregate[:shareCount],
        total_clicks: aggregate[:clickCount],
        engagement_rate: aggregate[:engagement]
      }
    rescue StandardError => e
      Rails.logger.error("[MemberAnalyticsService] Error fetching member analytics: #{e.class}: #{e.message}")
      {}
    end

    # Fetch per-post impression data for a list of post URNs
    # LinkedIn's memberCreatorPostAnalytics can filter by specific posts
    #
    # IMPORTANT: LinkedIn's /rest/posts API returns post IDs in one URN format
    # (e.g. urn:li:share:123) but the memberCreatorPostAnalytics endpoint may
    # return the same post keyed by a different URN format (e.g. urn:li:ugcPost:123).
    # We normalize by extracting the numeric ID suffix so lookups succeed
    # regardless of URN type prefix mismatch.
    def fetch_post_impressions(post_urns = nil)
      linkedin_member_id = @integration.platform_settings&.fetch("linkedin_user_id", nil)
      return {} if linkedin_member_id.blank?

      member_urn = "urn:li:member:#{linkedin_member_id}"

      data = @client.get(MEMBER_POST_ANALYTICS_ENDPOINT, params: {
        q: "memberCreator",
        memberCreator: member_urn,
        "timeIntervals.timeGranularityType": "DAY",
        "timeIntervals.start": (90.days.ago.to_i * 1000).to_s,
        "timeIntervals.end": (Time.current.to_i * 1000).to_s
      })

      elements = data["elements"] || []
      results = {}

      elements.each do |el|
        urn = el["share"] || el["ugcPost"]
        next unless urn.present?

        entry = {
          impressions: el["impressionCount"].to_i,
          unique_impressions: el["uniqueImpressionsCount"].to_i,
          likes: el["likeCount"].to_i,
          comments: el["commentCount"].to_i,
          shares: el["shareCount"].to_i,
          clicks: el["clickCount"].to_i
        }

        if results[urn]
          results[urn].each_key { |k| results[urn][k] += entry[k] }
        else
          results[urn] = entry
        end
      end

      # If specific post URNs were requested, match by numeric ID suffix to handle
      # URN type mismatches (e.g. urn:li:share:123 vs urn:li:ugcPost:123)
      if post_urns.present?
        requested_ids = post_urns.each_with_object({}) do |urn, map|
          numeric_id = extract_numeric_id(urn)
          map[numeric_id] = urn if numeric_id
        end

        matched = {}
        results.each do |api_urn, metrics|
          api_id = extract_numeric_id(api_urn)
          next unless api_id

          # Check if this API URN's numeric ID matches any requested URN
          if requested_ids.key?(api_id)
            original_urn = requested_ids[api_id]
            if matched[original_urn]
              matched[original_urn].each_key { |k| matched[original_urn][k] += metrics[k] }
            else
              matched[original_urn] = metrics.dup
            end
          end
        end

        return matched
      end

      results
    rescue StandardError => e
      Rails.logger.error("[MemberAnalyticsService] Error fetching post impressions: #{e.class}: #{e.message}")
      {}
    end

    # Fetch current follower count for the authenticated member
    def fetch_follower_count
      linkedin_member_id = @integration.platform_settings&.fetch("linkedin_user_id", nil)
      return nil if linkedin_member_id.blank?

      member_urn = "urn:li:member:#{linkedin_member_id}"

      data = @client.get(MEMBER_NETWORK_INFO_ENDPOINT, params: {
        q: "member",
        member: member_urn
      })

      data["followerCount"]
    rescue StandardError => e
      Rails.logger.error("[MemberAnalyticsService] Error fetching follower count: #{e.class}: #{e.message}")
      nil
    end

    private

    # Extract the numeric ID from a LinkedIn URN.
    # Handles formats like:
    #   urn:li:share:7000000000
    #   urn:li:ugcPost:7000000000
    #   urn:li:activity:7000000000
    # Returns the numeric suffix as a string, or nil if not found.
    def extract_numeric_id(urn)
      return nil unless urn.is_a?(String)
      match = urn.match(/(\d{5,})$/)
      match ? match[1] : nil
    end
  end
end
