# frozen_string_literal: true

module Recurring
  # Keeps idle Instagram connections from lapsing after 60 days, and asks for a
  # reconnect for the ones that already have.
  class RefreshInstagramTokensJob < ApplicationJob
    queue_as :default

    def perform
      Integration.active_integrations.by_platform("instagram")
                 .where(token_expires_at: ..Instagram::TokenRefresher::REFRESH_WINDOW.from_now)
                 .find_each { |integration| refresh(integration) }
    end

    private

    def refresh(integration)
      Instagram::TokenRefresher.call(integration)
    rescue Social::ReconnectRequiredError
      # Already marked and announced; the rest still need refreshing.
    end
  end
end
