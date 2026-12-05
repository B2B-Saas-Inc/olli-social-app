# frozen_string_literal: true

module Social
  # Tells the person who made a connection, and the workspace admins when it
  # includes a company account, that it has to be reconnected. Each network
  # words it in its own subclass.
  class ReconnectNotice
    NOTICES = {
      "linkedin" => "::Linkedin::ReconnectNotice",
      "twitter" => "::Twitter::ReconnectNotice",
      "facebook" => "::Meta::ReconnectNotice",
      "instagram" => "::Instagram::ReconnectNotice"
    }.freeze

    def self.for(integration)
      NOTICES.fetch(integration.platform).constantize.new(integration)
    end

    def initialize(integration)
      @integration = integration
      @workspace = integration.workspace
    end

    def network
      PostRules::NAMES.fetch(@integration.platform)
    end

    def title
      "Reconnect #{network}"
    end

    def settings_path
      "/app/#{@workspace.slug}/settings?tab=integrations"
    end

    def message(recipient)
      recipient.id == @integration.user_id ? owner_message : admin_message
    end

    def deliver
      recipients.each do |recipient|
        attempt { notify_in_app(recipient) }
        # Sent whatever the notification preferences say: nothing publishes
        # until someone acts.
        attempt { ConnectionMailer.reconnect(recipient, @integration).deliver_later }
      end
    end

    private

    def owner_name
      @integration.user.display_name.presence || @integration.user.email
    end

    def company_account?
      @integration.social_accounts.status_active.exists?(account_type: "organization")
    end

    def recipients
      owner = @integration.user
      people = owner.may_act_in?(@workspace) ? [owner] : []
      people += @workspace.admin_members.to_a if company_account?
      people.uniq.reject { |person| person.disabled_at.present? }
    end

    def notify_in_app(recipient)
      NotificationService.new(workspace: @workspace).notify(
        user: recipient,
        notification_type: "system_announcement",
        title: title,
        body: message(recipient),
        link: settings_path,
        metadata: { platform: @integration.platform, integration_id: @integration.id }
      )
    end

    # The connection is already marked, so one failed send must not stop the rest.
    def attempt
      yield
    rescue StandardError => e
      Rails.logger.error("[Social::ReconnectNotice] Integration #{@integration.id}: #{e.class}")
      report(e)
    end

    def report(error)
      Rails.error.report(error, handled: true, context: { user_id: @integration.user_id,
                                                          feature: "#{@integration.platform}_reconnect" })
    end
  end
end
