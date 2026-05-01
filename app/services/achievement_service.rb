# frozen_string_literal: true

class AchievementService
  def initialize(user, workspace)
    @user = user
    @workspace = workspace
  end

  def check_and_award!
    check_post_count_achievements!
    check_impression_achievements!
    check_streak_achievements!
    check_top_performer!
  end

  private

  def check_post_count_achievements!
    post_count = @workspace.calendar_events
                           .where(user: @user, status: :published)
                           .count

    award(:first_post, metadata: { post_count: post_count }) if post_count >= 1
    award(:ten_post_club, metadata: { post_count: post_count }) if post_count >= 10
    award(:fifty_post_club, metadata: { post_count: post_count }) if post_count >= 50
  end

  def check_impression_achievements!
    total_impressions = @workspace.calendar_events
                                  .where(user: @user, status: :published)
                                  .sum("(linkedin_metrics->>'impressions')::integer")

    award(:impressions_10k, metadata: { total: total_impressions }) if total_impressions >= 10_000
    award(:impressions_50k, metadata: { total: total_impressions }) if total_impressions >= 50_000
    award(:impressions_100k, metadata: { total: total_impressions }) if total_impressions >= 100_000
  end

  def check_streak_achievements!
    streak = UserStreak.find_by(user: @user, workspace: @workspace)
    return unless streak

    award(:streak_champion, metadata: { streak: streak.longest_streak }) if streak.longest_streak >= 30
  end

  def check_top_performer!
    # Award top_performer if user is currently rank 1
    # This is called after leaderboard computation in nightly job
  end

  def award(type, metadata: {})
    UserAchievement.find_or_create_by(
      user: @user,
      workspace: @workspace,
      achievement_type: type.to_s
    ) do |achievement|
      achievement.earned_at = Time.current
      achievement.metadata = metadata
    end
  end
end
