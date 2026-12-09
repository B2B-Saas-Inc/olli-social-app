# frozen_string_literal: true

module BioPages
  # Route constraint: every request on BIO_PAGE_DOMAIN.
  module DomainConstraint
    def self.matches?(request)
      Config.serves?(request.host)
    end
  end
end
