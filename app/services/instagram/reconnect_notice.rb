# frozen_string_literal: true

module Instagram
  # What people are told when Instagram stops accepting a connection.
  class ReconnectNotice < ::Social::ReconnectNotice
    private

    def owner_message
      "Instagram stopped accepting your connection#{for_handle} in #{@workspace.name}, so Olli Social can't " \
        "publish for it. Scheduled posts for it will fail until you reconnect. " \
        "Open Settings > Integrations and add the account again."
    end

    def admin_message
      "#{owner_name}'s Instagram connection#{for_handle} in #{@workspace.name} stopped working. " \
        "Ask them to reconnect it in Settings > Integrations."
    end

    def for_handle
      username = @integration.platform_settings&.dig("username")
      " for @#{username}" if username.present?
    end
  end
end
