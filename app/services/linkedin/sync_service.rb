
# frozen_string_literal: true
module Linkedin
class SyncService
def initialize(integration)
@integration = integration
@workspace = integration.workspace
end

def sync!  
  Rails.logger.info("[LinkedinSync] Starting sync for integration #{@integration.id}")

  sync_user_posts  
  sync_organization_posts  
  update_last_sync

  Rails.logger.info("[LinkedinSync] Completed sync for integration #{@integration.id}")  
end

private

def sync_user_posts  
  post_service = PostService.new(@integration)  
  posts = post_service.fetch_user_posts(count: 50)

  posts.each do |post|  
    sync_post_to_calendar(post, author_type: "user")  
  end  
rescue StandardError => e  
  Rails.logger.error("[LinkedinSync] Error syncing user posts: #{e.message}")  
end

def sync_organization_posts  
  org_service = OrganizationService.new(@integration)  
  organizations = org_service.fetch_organizations

  post_service = PostService.new(@integration)

  organizations.each do |org|  
    posts = post_service.fetch_organization_posts(organization_id: org[:id], count: 50)  
    posts.each do |post|  
      sync_post_to_calendar(post, author_type: "organization", organization: org)  
    end  
  rescue StandardError => e  
    Rails.logger.error("[LinkedinSync] Error syncing org #{org[:id]} posts: #{e.message}")  
  end  
end

def sync_post_to_calendar(post, author_type:, organization: nil)  
  return unless post[:id].present?

  event = @workspace.calendar_events.find_or_initialize_by(  
    platform: "linkedin",  
    platform_post_id: post[:id]  
  )

  event.assign_attributes(  
    user: @integration.user,  
    title: truncate_title(post[:text]),  
    content: post[:text],  
    scheduled_for: post[:created_at] || Time.current,  
    status: post[:lifecycle_state] == "PUBLISHED" ? :published : :scheduled,  
    platform_data: {  
      urn: post[:urn],  
      author: post[:author],  
      author_type: author_type,  
      organization_id: organization&.dig(:id),  
      organization_name: organization&.dig(:name),  
      visibility: post[:visibility]  
    }  
  )

  event.save!  
rescue StandardError => e  
  Rails.logger.error("[LinkedinSync] Error syncing post #{post[:id]}: #{e.message}")  
end

def update_last_sync  
  @integration.update!(last_sync_at: Time.current)  
end

def truncate_title(text)  
  return "LinkedIn Post" if text.blank?

  text.truncate(200, separator: " ")  
end  
end
end
