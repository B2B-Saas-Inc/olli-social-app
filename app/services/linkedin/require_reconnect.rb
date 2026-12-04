# frozen_string_literal: true

module Linkedin
  # Marks a connection LinkedIn has stopped accepting and tells the people who
  # can fix it. Only the call that moves it out of active does the telling, so
  # later runs and jobs racing this one stay quiet.
  class RequireReconnect
    # credentials: the [access_token, refresh_token] that were refused. A
    # connection renewed since then is left alone.
    #
    # Returns true when the connection needs reconnecting.
    def self.call(integration, credentials:)
      new(integration, credentials).call
    end

    def initialize(integration, credentials)
      @integration = integration
      @credentials = credentials
    end

    def call
      current, newly_marked = mark
      return false unless current&.status_error?

      @integration.reload
      if newly_marked
        list_accounts(current)
        ReconnectNotice.new(current).deliver
      end
      true
    end

    private

    def mark
      Integration.transaction do
        current = Integration.lock.find_by(id: @integration.id)
        next [current, false] unless current&.status_active? && unchanged?(current)

        current.update!(status: :error)
        [current, true]
      end
    end

    def unchanged?(current)
      @credentials == [current.access_token, current.refresh_token]
    end

    # Connections made before social accounts existed are only filled in while
    # active, and without accounts there is nothing to show the badge on.
    def list_accounts(integration)
      return if integration.social_accounts.exists?

      ::Social::AccountSync.new(integration).linkedin_from_settings
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { user_id: integration.user_id, feature: "linkedin_reconnect" })
    end
  end
end
