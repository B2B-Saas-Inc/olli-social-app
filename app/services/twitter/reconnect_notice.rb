# frozen_string_literal: true

module Twitter
  # What people are told when X stops accepting a connection.
  class ReconnectNotice < ::Social::ReconnectNotice
    private

    def owner_message
      with_other_connections(
        "X stopped accepting your connection#{for_handle} in #{@workspace.name}, so Olli Social can't publish " \
        "for it. Scheduled posts for it will fail until you reconnect. Sign in to x.com as " \
        "#{handle || "that account"}, then open Settings > Integrations and add the account again."
      )
    end

    def admin_message
      with_other_connections(
        "#{owner_name}'s X connection#{for_handle} in #{@workspace.name} stopped working. " \
        "Ask them to reconnect it in Settings > Integrations."
      )
    end

    def handle
      username = @integration.platform_settings&.dig("username")
      "@#{username}" if username.present?
    end

    def for_handle
      " for #{handle}" if handle
    end

    # X keeps one live grant per account for our app, so signing in again here
    # ends any other connection to the same account.
    def with_other_connections(text)
      return text unless connected_elsewhere?

      "#{text} X allows one Olli Social connection per X account, so reconnecting here can disconnect it elsewhere."
    end

    # Disconnected ones have given up their tokens, so they do not count.
    def connected_elsewhere?
      account_id = @integration.platform_settings&.dig("user_id")
      return false if account_id.blank?

      ::Integration.where(platform: "twitter", status: %i[active error])
                   .where("platform_settings->>'user_id' = ?", account_id)
                   .where.not(id: @integration.id)
                   .exists?
    end
  end
end
