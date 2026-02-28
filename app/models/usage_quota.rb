class UsageQuota < ApplicationRecord
include WorkspaceScoped

belongs_to :subscription_plan

# Validations
validates :workspace_id, uniqueness: true

# Methods
def limit_for(feature)
limits.fetch(feature.to_s, 0)
end

def usage_for(feature, period: nil)
period ||= Time.current.strftime("%Y-%m")
workspace.feature_usages
.where(feature: feature, period: period)
.sum(:count)
end

def quota_remaining(feature, period: nil)
limit = limit_for(feature)
return Float::INFINITY if limit.zero? || limit >= 999
[limit - usage_for(feature, period: period), 0].max
end

def quota_exceeded?(feature, period: nil)
limit = limit_for(feature)
return false if limit.zero? || limit >= 999
usage_for(feature, period: period) >= limit
end
end

