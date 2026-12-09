# frozen_string_literal: true

# Checks one workspace domain's DNS records and certificate.
class ShortLinkDomainCheckJob < ApplicationJob
  queue_as :integrations

  def perform(domain_id)
    domain = ShortLinkDomain.find_by(id: domain_id)
    ShortLinks::DomainCheck.new(domain).call if domain && (domain.status_pending_dns? || domain.status_pending_certificate?)
  end
end
