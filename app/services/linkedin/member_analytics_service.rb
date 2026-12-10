# frozen_string_literal: true

module Linkedin
  # Reads a member's own LinkedIn analytics with that member's token: post
  # numbers (r_member_postAnalytics) and follower count (r_member_profileAnalytics).
  #
  # LinkedIn answers only for the member who owns the token, so each employee's
  # posts must be read through that employee's own connection. Asking one
  # connection about another member's post gets nothing back.
  #
  # Documented at learn.microsoft.com/linkedin/marketing/community-management/members/
  # post-statistics and follower-statistics (version 202611). There is no batch
  # finder: one request reads one metric of one post.
  class MemberAnalyticsService
    POST_ANALYTICS_ENDPOINT = "/rest/memberCreatorPostAnalytics"
    FOLLOWERS_ENDPOINT = "/rest/memberFollowersCount"

    # Our key => LinkedIn queryType. Likes, comments and reposts come from
    # socialActions, which LinkedIn says agree better with what members see.
    # LINK_CLICKS exists from version 202604.
    POST_METRICS = {
      "impressions" => "IMPRESSION",
      "members_reached" => "MEMBERS_REACHED",
      "clicks" => "LINK_CLICKS"
    }.freeze
    # Read across all of a member's posts, natively posted ones included.
    PROFILE_METRICS = POST_METRICS.slice("impressions", "members_reached").freeze

    # Metrics LinkedIn refused with a 400 in this instance's reads, as
    # { "clicks" => "message" }. The other metrics are still read.
    attr_reader :refused

    def initialize(integration)
      @client = ApiClient.new(integration)
      @refused = {}
    end

    # Lifetime numbers of one of the member's own posts, as
    # { "impressions" => 120, "members_reached" => 80, "clicks" => 4 }.
    # A metric LinkedIn refused is left out. nil for a URN LinkedIn cannot
    # analyse (only share and ugcPost URNs can be).
    #
    # @raise [Faraday::Error, Linkedin::ReconnectRequiredError] when the read fails
    def post_totals(post_urn)
      entity = entity_param(post_urn)
      return unless entity

      POST_METRICS.filter_map do |key, query_type|
        count = total(key, q: "entity", entity: entity, queryType: query_type, aggregation: "TOTAL")
        [key, count] unless count.nil?
      end.to_h
    end

    # Numbers across all of the member's posts over the last `days` days.
    def profile_totals(days: 30)
      range = date_range(days.days.ago.to_date, Date.current + 1)

      PROFILE_METRICS.filter_map do |key, query_type|
        count = total(key, q: "me", queryType: query_type, aggregation: "TOTAL", dateRange: range)
        [key, count] unless count.nil?
      end.to_h
    end

    # The member's follower count now.
    #
    # @raise [Faraday::Error] for the caller to report
    def fetch_follower_count
      data = @client.get(FOLLOWERS_ENDPOINT, params: { q: "me" })
      data.dig("elements", 0, "memberFollowersCount")
    end

    private

    # Sums "count" over the elements: TOTAL gives one, but paging is allowed.
    # A 400 means LinkedIn will not give this metric here; anything else is
    # raised, since the next metric would fail the same way.
    def total(key, **params)
      data = @client.get(POST_ANALYTICS_ENDPOINT, params: params, restli: true)
      Array(data["elements"]).sum { |element| element["count"].to_i }
    rescue Faraday::BadRequestError => e
      @refused[key] ||= Social::ErrorMessage.from(e)
      nil
    end

    # A Rest.li union whose URN is URL-encoded. ugcPost URNs take the key "ugc".
    def entity_param(post_urn)
      kind = case post_urn.to_s
             when /\Aurn:li:share:\d+\z/ then "share"
             when /\Aurn:li:ugcPost:\d+\z/ then "ugc"
             end
      "(#{kind}:#{ERB::Util.url_encode(post_urn)})" if kind
    end

    # Start inclusive, end exclusive.
    def date_range(start_date, end_date)
      "(start:#{restli_date(start_date)},end:#{restli_date(end_date)})"
    end

    def restli_date(date)
      "(day:#{date.day},month:#{date.month},year:#{date.year})"
    end
  end
end
