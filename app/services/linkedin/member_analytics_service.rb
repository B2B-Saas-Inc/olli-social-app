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

      member_urn = "urn:li:person:#{linkedin_member_id}"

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
        acc[:impressionCount] += el["impressionCount"].to_i
        acc[:uniqueImpressionsCount] += el["uniqueImpressionsCount"].to_i
        acc[:likeCount]             += el["likeCount"].to_i
        acc[:commentCount]          += el["commentCount"].to_i
        acc[:shareCount]            += el["shareCount"].to_i
        acc[:clickCount]            += el["clickCount"].to_i
      end

      total_engagement = aggregate[:likeCount] + aggregate[:commentCount] + aggregate[:shareCount]
      aggregate[:engagement] = if aggregate[:impressionCount] > 0
                                 (total_engagement.to_f / aggregate[:impressionCount] * 100).round(4)
                               else
                                 0.0
                               end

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

    # Fetch per-post impression data for a list of post URNs.
    #
    # LinkedIn's memberCreatorPostAnalytics with timeGranularityType=DAY returns
    # daily AGGREGATES across all posts — elements have no "share"/"ugcPost" field.
    # To get per-post data you must filter the request by the specific post URN
    # using shares[0]=<urn> or ugcPosts[0]=<urn> with timeGranularityType=ALL.
    # We make one request per URN and aggregate across any returned elements.
    #
    # A failed request leaves that URN out of the result. Its error is yielded
    # to the block, if one is given, for the caller to report.
    def fetch_post_impressions(post_urns = nil)
      linkedin_member_id = @integration.platform_settings&.fetch("linkedin_user_id", nil)
      return {} if linkedin_member_id.blank?

      member_urn = "urn:li:person:#{linkedin_member_id}"
      urns_to_fetch = Array(post_urns).presence || []
      results = {}

      urns_to_fetch.each do |post_urn|
        # LinkedIn requires the post URN in the correct filter key.
        # ugcPost URNs use "ugcPosts[0]", share URNs use "shares[0]".
        post_filter_key = post_urn.include?("ugcPost") ? "ugcPosts[0]" : "shares[0]"

        params = {
          q: "memberCreator",
          memberCreator: member_urn,
          "timeIntervals.timeGranularityType": "ALL",
          "timeIntervals.start": (90.days.ago.to_i * 1000).to_s,
          "timeIntervals.end": (Time.current.to_i * 1000).to_s,
          post_filter_key => post_urn
        }

        data = @client.get(MEMBER_POST_ANALYTICS_ENDPOINT, params: params)
        elements = data["elements"] || []
        next if elements.empty?

        # Aggregate all returned elements (typically 1 for ALL granularity)
        entry = elements.each_with_object(
          impressions: 0, unique_impressions: 0,
          likes: 0, comments: 0, shares: 0, clicks: 0
        ) do |el, acc|
          acc[:impressions]        += el["impressionCount"].to_i
          acc[:unique_impressions] += el["uniqueImpressionsCount"].to_i
          acc[:likes]              += el["likeCount"].to_i
          acc[:comments]           += el["commentCount"].to_i
          acc[:shares]             += el["shareCount"].to_i
          acc[:clicks]             += el["clickCount"].to_i
        end

        results[post_urn] = entry
      rescue StandardError => e
        Rails.logger.error("[MemberAnalyticsService] Error fetching impressions for #{post_urn}: #{e.class}: #{e.message}")
        yield e if block_given?
      end

      results
    rescue StandardError => e
      Rails.logger.error("[MemberAnalyticsService] Error fetching post impressions: #{e.class}: #{e.message}")
      yield e if block_given?
      {}
    end

    # Fetch current follower count for the authenticated member.
    # Request errors are raised for the caller to report.
    def fetch_follower_count
      linkedin_member_id = @integration.platform_settings&.fetch("linkedin_user_id", nil)
      return nil if linkedin_member_id.blank?

      member_urn = "urn:li:person:#{linkedin_member_id}"

      data = @client.get(MEMBER_NETWORK_INFO_ENDPOINT, params: {
                           q: "member",
                           member: member_urn
                         })

      data["followerCount"]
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
