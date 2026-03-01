
# frozen_string_literal: true
module Linkedin
class PostService
UGC_POSTS_ENDPOINT = "/v2/ugcPosts"
SHARES_ENDPOINT = "/v2/shares"
SOCIAL_ACTIONS_ENDPOINT = "/v2/socialActions"
ORGANIZATION_SHARES_ENDPOINT = "/v2/shares"
SHARE_STATISTICS_ENDPOINT = "/v2/organizationalEntityShareStatistics"

def initialize(integration)  
  @client = ApiClient.new(integration)  
  @integration = integration  
end

# Create a post on behalf of user or organization  
def create_post(text:, author_urn:, visibility: "PUBLIC", media_ids: [])  
  body = build_ugc_post_body(text: text, author_urn: author_urn, visibility: visibility, media_ids: media_ids)  
  @client.post(UGC_POSTS_ENDPOINT, body: body)  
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
def fetch_organization_posts(organization_id:, count: 20, start: 0)  
  data = @client.get(UGC_POSTS_ENDPOINT, params: {  
    q: "authors",  
    authors: "List(urn:li:organization:#{organization_id})",  
    count: count,  
    start: start,  
    sortBy: "LAST_MODIFIED"  
  })

  (data["elements"] || []).map { |post| normalize_post(post) }  
end

# Fetch user's own posts  
def fetch_user_posts(count: 20, start: 0)  
  data = @client.get(UGC_POSTS_ENDPOINT, params: {  
    q: "authors",  
    authors: "List(urn:li:person:#{@integration.platform_settings&.fetch('linkedin_user_id', nil)})",
    count: count,  
    start: start,  
    sortBy: "LAST_MODIFIED"  
  })

  (data["elements"] || []).map { |post| normalize_post(post) }  
end

# Fetch analytics for organization posts  
def fetch_analytics(organization_id: nil, start_date: nil, end_date: nil)  
  return {} unless organization_id

  start_ts = (start_date ? Date.parse(start_date) : 30.days.ago.to_date).to_time.to_i * 1000  
  end_ts = (end_date ? Date.parse(end_date) : Date.current).to_time.to_i * 1000

  data = @client.get(SHARE_STATISTICS_ENDPOINT, params: {  
    q: "organizationalEntity",  
    organizationalEntity: "urn:li:organization:#{organization_id}",  
    "timeIntervals.timeGranularityType" => "DAY",  
    "timeIntervals.timeRange.start" => start_ts,  
    "timeIntervals.timeRange.end" => end_ts  
  })

  normalize_analytics(data)  
end

# Fetch metrics for a single post by its URN/ID
# LinkedIn's socialActions endpoint provides likes, comments, and shares.
# For impressions we fall back to the shareStatistics endpoint if the post
# belongs to an organization (personal posts don't expose impressions).
def fetch_post_metrics(post_urn)
  encoded_urn = ERB::Util.url_encode(post_urn)

  data = @client.get("#{SOCIAL_ACTIONS_ENDPOINT}/#{encoded_urn}")

  likes = data.dig("likesSummary", "totalLikes").to_i
  comments = data.dig("commentsSummary", "totalFirstLevelComments").to_i

  # socialActions doesn't expose shares directly — use the aggregatedTotalShareStatistics
  shares = data.dig("sharesSummary", "totalShares").to_i

  # Impressions require the shareStatistics endpoint (org posts only)
  impressions = 0
  clicks = 0
  if post_urn.include?("organization")
    org_id = @integration.platform_settings&.dig("selected_organization_id")
    if org_id
      stats = fetch_single_post_statistics(post_urn, org_id)
      impressions = stats[:impressions]
      clicks = stats[:clicks]
    end
  end

  { success: true, data: { impressions: impressions, likes: likes, comments: comments, shares: shares, clicks: clicks } }
rescue Faraday::ResourceNotFound
  { success: false, error: "Post not found" }
rescue StandardError => e
  { success: false, error: e.message }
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

def build_ugc_post_body(text:, author_urn:, visibility:, media_ids:)  
  body = {  
    author: author_urn,  
    lifecycleState: "PUBLISHED",  
    specificContent: {  
      "com.linkedin.ugc.ShareContent" => {  
        shareCommentary: {  
          text: text  
        },  
        shareMediaCategory: media_ids.any? ? "IMAGE" : "NONE"  
      }  
    },  
    visibility: {  
      "com.linkedin.ugc.MemberNetworkVisibility" => visibility  
    }  
  }

  if media_ids.any?  
    body[:specificContent]["com.linkedin.ugc.ShareContent"][:media] = media_ids.map do |media_id|  
      {  
        status: "READY",  
        media: media_id  
      }  
    end  
  end

  body  
end

def normalize_post(post)  
  {  
    id: post["id"],  
    urn: post["id"],  
    author: post["author"],  
    text: post.dig("specificContent", "com.linkedin.ugc.ShareContent", "shareCommentary", "text"),  
    created_at: post.dig("created", "time") ? Time.at(post.dig("created", "time") / 1000) : nil,  
    lifecycle_state: post["lifecycleState"],  
    visibility: post.dig("visibility", "com.linkedin.ugc.MemberNetworkVisibility")  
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
