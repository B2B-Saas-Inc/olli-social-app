# frozen_string_literal: true

class LinkedinTokenRefreshJob < ApplicationJob
  queue_as :default
  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  def perform
    Integration.by_platform("linkedin")
               .active_integrations
               .needs_refresh
               .find_each do |integration|
                 refresh_token(integration)
               end
  end

  private

  def refresh_token(integration)
    Rails.logger.info("[LinkedinTokenRefresh] Refreshing token for integration #{integration.id}")

    oauth = Linkedin::OAuthService.new
    oauth.refresh_token(integration)

    Rails.logger.info("[LinkedinTokenRefresh] Token refreshed successfully for integration #{integration.id}")
  rescue StandardError => e
    Rails.logger.error("[LinkedinTokenRefresh] Failed to refresh token for integration #{integration.id}: #{e.message}")
    Rails.error.report(e, handled: true)

    integration.update!(status: :error) if integration.token_expired?

    NotificationService.new(workspace: integration.workspace).notify(
      user: integration.user,
      notification_type: "system_announcement",
      title: "LinkedIn connection issue",
      body: "Your LinkedIn connection needs to be re-authorized. Please reconnect your account.",
      metadata: { platform: "linkedin", integration_id: integration.id }
    )
  end
end
