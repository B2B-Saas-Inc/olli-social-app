# frozen_string_literal: true

module Recurring
  # Asks for a reconnect as soon as an Instagram token lapses, rather than when
  # the next scheduled post fails.
  class ExpireInstagramConnectionsJob < ApplicationJob
    queue_as :default

    def perform
      Integration.active_integrations.by_platform("instagram")
                 .where(token_expires_at: ..Time.current)
                 .find_each { |integration| expire(integration) }
    end

    private

    def expire(integration)
      Instagram::ConnectionToken.call(integration)
    rescue Social::ReconnectRequiredError
      # Marked and announced; the rest still need checking.
    end
  end
end
