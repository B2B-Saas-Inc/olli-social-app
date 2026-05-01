class UsageTrackingService
  attr_reader :workspace

  def initialize(workspace)
    @workspace = workspace
  end

  def track(feature:, user: nil, amount: 1)
    FeatureUsage.increment_usage!(
      workspace_id: workspace.id,
      user_id: user&.id,
      feature: feature,
      amount: amount
    )
  end

  def check_quota(feature:)
    quota = workspace.usage_quota
    return { allowed: true, reason: "No quota configured." } unless quota

    if quota.quota_exceeded?(feature)
      {
        allowed: false,
        reason: "Quota exceeded for #{feature}.",
        limit: quota.limit_for(feature),
        current_usage: quota.usage_for(feature),
        remaining: 0
      }
    else
      {
        allowed: true,
        limit: quota.limit_for(feature),
        current_usage: quota.usage_for(feature),
        remaining: quota.quota_remaining(feature)
      }
    end
  end

  def usage_summary(period: nil)
    period ||= Time.current.strftime("%Y-%m")

    usages = workspace.feature_usages.for_period(period).group(:feature).sum(:count)
    quota = workspace.usage_quota

    usages.each_with_object({}) do |(feature, count), summary|
      limit = quota&.limit_for(feature) || 0
      summary[feature] = {
        count: count,
        limit: limit,
        remaining: limit > 0 ? [limit - count, 0].max : nil,
        percentage: limit > 0 ? ((count.to_f / limit) * 100).round(1) : nil
      }
    end
  end
end
