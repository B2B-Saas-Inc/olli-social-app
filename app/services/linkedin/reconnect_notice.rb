# frozen_string_literal: true

module Linkedin
  # What people are told when LinkedIn stops accepting a connection.
  class ReconnectNotice < ::Social::ReconnectNotice
    def deliver
      list_accounts
      super
    end

    private

    def owner_message
      "LinkedIn stopped accepting your connection in #{@workspace.name}, so Olli Social can't publish or sync " \
        "for its accounts. Scheduled posts for them will fail until you reconnect. " \
        "Open Settings > Integrations and choose Connect LinkedIn."
    end

    def admin_message
      "#{owner_name}'s LinkedIn connection in #{@workspace.name} stopped working, including its company page " \
        "access. Ask them to reconnect it in Settings > Integrations. You can also connect your own LinkedIn " \
        "account, but posts already scheduled won't move to it."
    end

    # A selected company page counts even before it is listed as an account.
    def company_account?
      @integration.platform_settings&.dig("selected_organization_id").present? || super
    end

    # Connections made before social accounts existed are only filled in while
    # active, and without accounts there is nothing to show the badge on.
    def list_accounts
      return if @integration.social_accounts.exists?

      ::Social::AccountSync.new(@integration).linkedin_from_settings
    rescue StandardError => e
      report(e)
    end
  end
end
