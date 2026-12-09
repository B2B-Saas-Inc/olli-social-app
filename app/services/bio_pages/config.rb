# frozen_string_literal: true

module BioPages
  # Where Link in bio pages are served. Pages are off everywhere until
  # BIO_PAGE_DOMAIN is set, so this can ship before the domain exists.
  module Config
    def self.domain
      ENV["BIO_PAGE_DOMAIN"].to_s.strip.downcase.delete_prefix("https://").delete_suffix("/").presence
    end

    def self.enabled?
      domain.present?
    end

    def self.serves?(host)
      enabled? && host.to_s.casecmp?(domain)
    end

    def self.marketing_url
      ENV.fetch("MARKETING_URL", "https://ollisocial.com")
    end
  end
end
