class LinkedinSyncJob < ApplicationJob
queue_as :integrations

Syncs LinkedIn posts and metrics for a user's integration.
Phase 2: Implement LinkedIn API calls via LinkedInService.
@param integration_id [String] UUID of the Integration record
@param sync_type [String] "posts", "metrics", "mentions", or "all"
def perform(integration_id, sync_type = "all")
integration = Integration.find(integration_id)

return unless integration.status_active?  
return if integration.token_expired?

Rails.logger.info("[LinkedinSyncJob] Syncing #{sync_type} for integration #{integration_id}")

# Phase 2: Implement actual LinkedIn API sync  
# LinkedInService.new(integration).sync(sync_type)

integration.touch(:last_sync_at)  
rescue ActiveRecord::RecordNotFound => e
Rails.logger.warn("[LinkedinSyncJob] Integration not found: #{integration_id}")
rescue => e
Rails.logger.error("[LinkedinSyncJob] Failed: #{e.message}")
integration&.update(status: :error) if integration
raise # Re-raise to trigger retry
end
end

