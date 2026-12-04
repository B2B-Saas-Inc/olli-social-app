# frozen_string_literal: true

module Recurring
  # Keeps idle Instagram connections from lapsing after 60 days.
  class RefreshInstagramTokensJob < ApplicationJob
    queue_as :default

    def perform
      Integration.active_integrations.by_platform("instagram")
                 .where(token_expires_at: Time.current..Instagram::TokenRefresher::REFRESH_WINDOW.from_now)
                 .find_each { |integration| Instagram::TokenRefresher.call(integration) }
    end
  end
end
