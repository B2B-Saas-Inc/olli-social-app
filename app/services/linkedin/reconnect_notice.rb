# frozen_string_literal: true

module Linkedin
  # Tells the person who connected LinkedIn, and the workspace admins when the
  # connection includes a company page, that it has to be reconnected.
  class ReconnectNotice
    TITLE = "Reconnect LinkedIn"

    def self.settings_path(workspace)
      "/app/#{workspace.slug}/settings?tab=integrations"
    end

    def self.message(integration, recipient)
      workspace = integration.workspace.name

      if recipient.id == integration.user_id
        "LinkedIn stopped accepting your connection in #{workspace}, so Olli Social can't publish or sync " \
          "for its accounts. Scheduled posts for them will fail until you reconnect. " \
          "Open Settings > Integrations and choose Connect LinkedIn."
      else
        owner = integration.user.display_name.presence || integration.user.email
        "#{owner}'s LinkedIn connection in #{workspace} stopped working, including its company page access. " \
          "Ask them to reconnect it in Settings > Integrations. You can also connect your own LinkedIn " \
          "account, but posts already scheduled won't move to it."
      end
    end

    def initialize(integration)
      @integration = integration
      @workspace = integration.workspace
    end

    def deliver
      recipients.each do |recipient|
        attempt { notify_in_app(recipient) }
        # Sent whatever the notification preferences say: nothing publishes
        # until someone acts.
        attempt { ConnectionMailer.linkedin_reconnect(recipient, @integration).deliver_later }
      end
    end

    private

    def recipients
      owner = @integration.user
      people = owner.may_act_in?(@workspace) ? [owner] : []
      people += @workspace.admin_members.to_a if company_pages?
      people.uniq.reject { |person| person.disabled_at.present? }
    end

    def company_pages?
      @integration.platform_settings&.dig("selected_organization_id").present? ||
        @integration.social_accounts.status_active.exists?(account_type: "organization")
    end

    def notify_in_app(recipient)
      NotificationService.new(workspace: @workspace).notify(
        user: recipient,
        notification_type: "system_announcement",
        title: TITLE,
        body: self.class.message(@integration, recipient),
        link: self.class.settings_path(@workspace),
        metadata: { platform: "linkedin", integration_id: @integration.id }
      )
    end

    # The connection is already marked, so one failed send must not stop the rest.
    def attempt
      yield
    rescue StandardError => e
      Rails.logger.error("[Linkedin::ReconnectNotice] Integration #{@integration.id}: #{e.class}")
      Rails.error.report(e, handled: true, context: { user_id: @integration.user_id, feature: "linkedin_reconnect" })
    end
  end
end
