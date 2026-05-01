class UsageQuota < ApplicationRecord
  include WorkspaceScoped

  belongs_to :subscription_plan

  # Validations
  validates :workspace_id, uniqueness: true

  # Methods
  def limit_for(feature)
    limits.fetch(feature.to_s, nil)
  end

  def unlimited?(feature)
    limit = limit_for(feature)
    limit.nil? || limit == -1
  end

  def blocked?(feature)
    limit_for(feature) == 0
  end

  def within_quota?(feature, period: nil)
    return false if blocked?(feature)
    return true if unlimited?(feature)

    usage_for(feature, period: period) < limit_for(feature)
  end

  def usage_for(feature, period: nil)
    period ||= Time.current.strftime("%Y-%m")
    workspace.feature_usages
             .where(feature: feature, period: period)
             .sum(:count)
  end

  def quota_remaining(feature, period: nil)
    return 0 if blocked?(feature)
    return Float::INFINITY if unlimited?(feature)

    [limit_for(feature) - usage_for(feature, period: period), 0].max
  end

  def quota_exceeded?(feature, period: nil)
    return true if blocked?(feature)
    return false if unlimited?(feature)

    usage_for(feature, period: period) >= limit_for(feature)
  end
end
