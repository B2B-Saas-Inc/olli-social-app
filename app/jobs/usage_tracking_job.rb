class UsageTrackingJob < ApplicationJob
queue_as :default

# Asynchronously tracks feature usage to avoid blocking request threads.
# @param workspace_id [String] UUID of the workspace
# @param feature [String] Feature being tracked
# @param user_id [String, nil] UUID of the user (optional)
# @param amount [Integer] Usage increment amount (default: 1)
def perform(workspace_id, feature, user_id = nil, amount = 1)
workspace = Workspace.find(workspace_id)

FeatureUsage.increment_usage!(  
  workspace_id: workspace.id,  
  user_id: user_id,  
  feature: feature,  
  amount: amount  
)

Rails.logger.debug("[UsageTrackingJob] Tracked #{feature} +#{amount} for workspace #{workspace.slug}")  
rescue ActiveRecord::RecordNotFound => e
Rails.logger.warn("[UsageTrackingJob] Workspace not found: #{workspace_id}")
end
end

