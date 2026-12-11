# frozen_string_literal: true

# Ranks a workspace's active members by the points they earned in a period.
# Points come from one ledger (Points::Ledger), the same entries that make up
# each member's redeemable balance, so an all-time score is the member's
# total_earned. The leaderboard endpoint and the avatar's get_leaderboard tool
# share these scores.
class LeaderboardService
  AMPLIFICATION_KINDS = %w[amplification_like amplification_comment amplification_repost].freeze
  IMPRESSIONS_PER_POINT = Points::Ledger::IMPRESSIONS_PER_POINT
  # Which ledger kinds make up each source of points the leaderboard shows.
  POINT_SOURCES = {
    drafts: %w[draft_created],
    published: %w[post_published],
    amplifications: AMPLIFICATION_KINDS + %w[amplification_self_reported],
    linkedin: %w[engagement_likes engagement_comments engagement_shares linkedin_reach]
  }.freeze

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
    @periods = {}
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

  # => { drafts:, published:, amplifications:, verified_amplifications:,
  #      self_reported_amplifications:, likes:, comments:, shares:,
  #      impressions:, members_reached:, points:, total: }
  # Counts are how many things earned points; total is the points, and
  # points splits it by source: drafts, published, amplifications and linkedin
  # (likes, comments and shares on the member's posts, and their reach).
  # impressions and members_reached are what LinkedIn gave the member as author
  # on personal posts published in the period; their points (one per
  # IMPRESSIONS_PER_POINT) are in the ledger, credited as the numbers arrive.
  def score(user, start_date, end_date)
    rows = period(start_date, end_date).fetch(user.id, {})
    quantity = ->(kind) { rows.dig(kind, :quantity).to_i }
    points = ->(kinds) { kinds.sum { |kind| rows.dig(kind, :points).to_i } }
    verified = AMPLIFICATION_KINDS.sum { |kind| quantity.call(kind) }
    self_reported = quantity.call("amplification_self_reported")

    {
      drafts: quantity.call("draft_created"),
      published: quantity.call("post_published"),
      amplifications: verified + self_reported,
      verified_amplifications: verified,
      self_reported_amplifications: self_reported,
      likes: quantity.call("engagement_likes"),
      comments: quantity.call("engagement_comments"),
      shares: quantity.call("engagement_shares"),
      points: POINT_SOURCES.transform_values(&points),
      total: rows.values.sum { |row| row[:points] }
    }.merge(reach(user, start_date..end_date))
  end

  private

  # { user_id => { kind => { quantity:, points: } } }, one query per period.
  def period(start_date, end_date)
    @periods[[start_date, end_date]] ||=
      @workspace.point_entries.between(start_date..end_date).group(:user_id, :kind)
                .pluck(:user_id, :kind, Arel.sql("SUM(quantity)"), Arel.sql("SUM(points)"))
                .each_with_object(Hash.new { |h, k| h[k] = {} }) do |(user_id, kind, quantity, points), by_user|
                  by_user[user_id][kind] = { quantity: quantity.to_i, points: points.to_i }
                end
  end

  def reach(user, range)
    @workspace.calendar_events.where(user: user, platform: "linkedin", status: :published, created_at: range)
              .where("calendar_events.linkedin_metrics->>'impressions_source' = 'member_analytics'")
              .pick(Arel.sql("COALESCE(SUM((calendar_events.linkedin_metrics->>'impressions')::bigint), 0)"),
                    Arel.sql("COALESCE(SUM((calendar_events.linkedin_metrics->>'members_reached')::bigint), 0)"))
              .then { |impressions, reached| { impressions: impressions.to_i, members_reached: reached.to_i } }
  end
end
