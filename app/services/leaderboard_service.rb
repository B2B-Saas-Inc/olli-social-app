# frozen_string_literal: true

# Ranks a workspace's active members by what they did in a period. The
# leaderboard endpoint and the avatar's get_leaderboard tool share these scores.
class LeaderboardService
  DRAFT_POINTS = 1
  PUBLISHED_POINTS = 3
  AMPLIFICATION_POINTS = 2
  ENGAGEMENT_POINTS = { likes: 1, comments: 2, shares: 3 }.freeze
  # Reach on personal LinkedIn posts: one point per this many impressions,
  # counted over the period's total so small posts still add up.
  IMPRESSIONS_PER_POINT = 100

  # The calendar period behind each of the avatar tool's period names.
  def self.calendar_range(period)
    now = Time.current

    case period
    when "week" then [now.beginning_of_week, now.end_of_week]
    when "quarter" then [now.beginning_of_quarter, now.end_of_quarter]
    when "all_time" then [Time.zone.local(2020, 1, 1), now]
    else [now.beginning_of_month, now.end_of_month]
    end
  end

  def initialize(workspace)
    @workspace = workspace
  end

  def memberships(team_id: nil)
    memberships = @workspace.workspace_memberships.active_members.includes(:user)
    return memberships if team_id.blank?

    memberships.where(user_id: @workspace.teams.find(team_id).members.pluck(:id))
  end

  # [[user, score], ...] with the highest total first.
  def ranking(start_date, end_date, team_id: nil)
    memberships(team_id: team_id)
      .map { |membership| [membership.user, score(membership.user, start_date, end_date)] }
      .sort_by { |_user, score| -score[:total] }
  end

  # => { drafts:, published:, amplifications:, likes:, comments:, shares:,
  #      impressions:, members_reached:, total: }
  def score(user, start_date, end_date)
    range = start_date..end_date

    counts = {
      drafts: @workspace.drafts.where(user: user, created_at: range).count,
      published: published_posts(user, range).count,
      amplifications: AmplificationParticipant.joins(:amplification_post)
                                              .where(user: user, created_at: range,
                                                     amplification_posts: { workspace_id: @workspace.id })
                                              .count
    }.merge(linkedin_engagement(user, range))

    counts.merge(total: total(counts))
  end

  private

  def published_posts(user, range)
    @workspace.calendar_events.where(user: user, status: :published, created_at: range)
  end

  def linkedin_engagement(user, range)
    metrics = published_posts(user, range).where(platform: "linkedin").map { |post| post.linkedin_metrics || {} }
    # Only numbers LinkedIn gave the author count as reach. A company page
    # post's impressions are the page's total shared out, an estimate.
    measured = metrics.select { |m| m["impressions_source"] == "member_analytics" }

    engagement = ENGAGEMENT_POINTS.keys.index_with { |key| metrics.sum { |m| m[key.to_s].to_i } }
    reach = %i[impressions members_reached].index_with { |key| measured.sum { |m| m[key.to_s].to_i } }
    engagement.merge(reach)
  end

  def total(counts)
    (counts[:drafts] * DRAFT_POINTS) +
      (counts[:published] * PUBLISHED_POINTS) +
      (counts[:amplifications] * AMPLIFICATION_POINTS) +
      ENGAGEMENT_POINTS.sum { |key, points| counts[key] * points } +
      (counts[:impressions] / IMPRESSIONS_PER_POINT)
  end
end
