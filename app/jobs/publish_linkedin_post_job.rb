# frozen_string_literal: true

class PublishLinkedinPostJob < ApplicationJob
  queue_as :integrations

  def perform(calendar_event_id)
    event = CalendarEvent.includes(:integration, :workspace, :user).find(calendar_event_id)
    integration = event.integration

    post_service = Linkedin::PostService.new(integration)

    response = if event.author_type == "organization"
                 org_id = integration.platform_settings&.fetch("selected_organization_id", nil)
                 post_service.create_organization_post(text: event.content, organization_id: org_id)
               else
                 post_service.create_user_post(text: event.content)
               end

    event.update!(
      status: :published,
      linkedin_post_id: response["id"]
    )

    # Queue a metrics sync after a short delay so LinkedIn has time to compute stats
    LinkedinSyncJob.set(wait: 5.minutes).perform_later(event.workspace_id)
  rescue StandardError => e
    Rails.logger.error("[PublishLinkedinPostJob] Failed for CalendarEvent #{calendar_event_id}: #{e.message}")

    event&.update(status: :failed)

    if event&.user && event&.workspace
      NotificationService.new(workspace: event.workspace).notify(
        user: event.user,
        title: "LinkedIn post failed to publish",
        notification_type: "content_failed",
        body: "Your scheduled LinkedIn post could not be published: #{e.message}",
        link: "/calendar",
        metadata: { calendar_event_id: calendar_event_id }
      )
    end
  end
end
