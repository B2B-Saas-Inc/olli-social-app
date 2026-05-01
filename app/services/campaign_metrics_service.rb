# frozen_string_literal: true

class CampaignMetricsService
  DEFAULT_CPM = 6.0 # $6 per 1,000 impressions

  def initialize(campaign)
    @campaign = campaign
    @workspace = campaign.workspace
  end

  def compute
    posts = @workspace.calendar_events
                      .where(campaign_id: @campaign.id, status: :published)
                      .includes(:user)

    return empty_metrics if posts.empty?

    totals = aggregate_totals(posts)
    by_member = aggregate_by_member(posts)
    emv = compute_emv(totals[:total_impressions])

    {
      total_posts: posts.size,
      total_impressions: totals[:total_impressions],
      total_likes: totals[:total_likes],
      total_comments: totals[:total_comments],
      total_shares: totals[:total_shares],
      total_clicks: totals[:total_clicks],
      total_engagement: totals[:total_engagement],
      engagement_rate: totals[:engagement_rate],
      emv_usd: emv,
      participating_members: by_member.size,
      by_member: by_member
    }
  end

  private

  def aggregate_totals(posts)
    impressions = 0
    likes = 0
    comments = 0
    shares = 0
    clicks = 0

    posts.each do |post|
      m = post.linkedin_metrics || {}
      impressions += m["impressions"].to_i
      likes       += m["likes"].to_i
      comments    += m["comments"].to_i
      shares      += m["shares"].to_i
      clicks      += m["clicks"].to_i
    end

    engagement = likes + comments + shares
    rate = impressions > 0 ? (engagement.to_f / impressions * 100).round(2) : 0.0

    {
      total_impressions: impressions,
      total_likes: likes,
      total_comments: comments,
      total_shares: shares,
      total_clicks: clicks,
      total_engagement: engagement,
      engagement_rate: rate
    }
  end

  def aggregate_by_member(posts)
    by_user = posts.group_by(&:user)

    by_user.map do |user, user_posts|
      imp = user_posts.sum { |p| p.linkedin_metrics&.dig("impressions").to_i }
      eng = user_posts.sum do |p|
        m = p.linkedin_metrics || {}
        m["likes"].to_i + m["comments"].to_i + m["shares"].to_i
      end

      {
        user_id: user.id,
        display_name: user.display_name,
        photo_url: user.profile_photo_url,
        posts_count: user_posts.size,
        impressions: imp,
        engagement: eng,
        emv_usd: compute_emv(imp)
      }
    end.sort_by { |m| -m[:impressions] }
  end

  def compute_emv(impressions)
    cpm = @workspace.metadata&.dig("emv_cpm") || DEFAULT_CPM
    ((impressions.to_f / 1000) * cpm).round(2)
  end

  def empty_metrics
    {
      total_posts: 0, total_impressions: 0, total_likes: 0,
      total_comments: 0, total_shares: 0, total_clicks: 0,
      total_engagement: 0, engagement_rate: 0.0,
      emv_usd: 0.0, participating_members: 0, by_member: []
    }
  end
end
