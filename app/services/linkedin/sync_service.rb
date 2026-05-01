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

      Rails.logger.info("[LinkedinSync] Fetched #{posts.size} user posts")

      posts.each do |post|
        sync_post_to_calendar(post, author_type: "user")
      end
    rescue StandardError => e
      Rails.logger.error("[LinkedinSync] Error syncing user posts: #{e.class}: #{e.message}")
      Rails.logger.error(e.backtrace&.first(5)&.join("\n"))
    end

    def sync_organization_posts
      # Only sync the org explicitly associated with this workspace.
      # The user may be admin of many LinkedIn pages — importing all of them
      # would bleed unrelated company posts into this workspace's calendar.
      selected_org_id = @integration.platform_settings&.dig("selected_organization_id")
      return unless selected_org_id.present?

      org = {
        id: selected_org_id,
        name: @integration.platform_settings&.dig("selected_organization_name")
      }

      post_service = PostService.new(@integration)
      posts = post_service.fetch_organization_posts(organization_id: org[:id], count: 50)
      Rails.logger.info("[LinkedinSync] Fetched #{posts.size} posts for org #{org[:id]} (#{org[:name]})")

      posts.each do |post|
        sync_post_to_calendar(post, author_type: "organization", organization: org)
      end
    rescue StandardError => e
      Rails.logger.error("[LinkedinSync] Error syncing org #{selected_org_id} posts: #{e.class}: #{e.message}")
      Rails.logger.error(e.backtrace&.first(5)&.join("\n"))
    end

    def sync_post_to_calendar(post, author_type:, organization: nil)
      return unless post[:id].present?

      event = @workspace.calendar_events.find_or_initialize_by(
        platform: "linkedin",
        linkedin_post_id: post[:id]
      )

      event.assign_attributes(
        user: @integration.user,
        integration: @integration,
        title: truncate_title(post[:text]),
        content: post[:text],
        author_type: author_type == "organization" ? "organization" : "personal",
        scheduled_for: post[:created_at] || Time.current,
        status: post[:lifecycle_state] == "PUBLISHED" ? :published : :scheduled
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
