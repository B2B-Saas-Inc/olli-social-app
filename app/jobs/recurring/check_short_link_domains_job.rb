# frozen_string_literal: true

module Recurring
  # Moves every domain still being set up along, so an admin doesn't have to
  # keep pressing "Check DNS".
  class CheckShortLinkDomainsJob < ApplicationJob
    queue_as :integrations

    def perform
      ShortLinkDomain.where(status: %w[pending_dns pending_certificate]).find_each do |domain|
        ShortLinkDomainCheckJob.perform_later(domain.id)
      end
    end
  end
end
