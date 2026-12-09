# frozen_string_literal: true

module BioPages
  # Where Link in bio pages are served: bio.ollisocial.com/<handle> everywhere,
  # unless BIO_PAGE_DOMAIN names another host (a staging environment, say). The
  # module flag, not this, decides who can build a page.
  module Config
    DEFAULT_DOMAIN = "bio.ollisocial.com"

    def self.domain
      ENV["BIO_PAGE_DOMAIN"].to_s.strip.downcase.delete_prefix("https://").delete_suffix("/").presence || DEFAULT_DOMAIN
    end

    def self.serves?(host)
      host.to_s.casecmp?(domain)
    end

    def self.marketing_url
      ENV.fetch("MARKETING_URL", "https://ollisocial.com")
    end
  end
end
