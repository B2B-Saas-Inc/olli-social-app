class LifecycleEmailJob < ApplicationJob
queue_as :mailers

Sends lifecycle and transactional emails.
Phase 2: Implement via ActionMailer + Resend.
@param email_type [String] Type of email to send
@param record_id [String] UUID of the associated record
@param options [Hash] Additional options for the email
def perform(email_type, record_id, options = {})
Rails.logger.info("[LifecycleEmailJob] Sending #{email_type} for record #{record_id}")

case email_type  
when "workspace_invitation"  
  # Phase 2: Send workspace invitation email  
  # invitation = WorkspaceInvitation.find(record_id)  
  # WorkspaceMailer.invitation(invitation).deliver_now  
when "campaign_assigned"  
  # Phase 2: Send campaign assignment notification  
  # assignment = CampaignAssignment.find(record_id)  
  # CampaignMailer.assigned(assignment).deliver_now  
when "welcome"  
  # Phase 2: Send welcome email  
  # user = User.find(record_id)  
  # UserMailer.welcome(user).deliver_now  
when "password_reset"  
  # Handled by Devise automatically  
when "weekly_digest"  
  # Phase 2: Send weekly activity digest  
  # user = User.find(record_id)  
  # DigestMailer.weekly(user, options[:workspace_id]).deliver_now  
else  
  Rails.logger.warn("[LifecycleEmailJob] Unknown email type: #{email_type}")  
end  
rescue ActiveRecord::RecordNotFound => e
Rails.logger.warn("[LifecycleEmailJob] Record not found: #{record_id}")
end
end

