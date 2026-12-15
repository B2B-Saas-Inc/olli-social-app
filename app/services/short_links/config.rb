# frozen_string_literal: true

module ShortLinks
  # Olli's own short-link domain. Shortening is off everywhere until
  # SHORT_LINK_DOMAIN is set, so this can ship before the domain exists.
  module Config
    CODE_LENGTH = 7

    def self.default_host
      ENV["SHORT_LINK_DOMAIN"].to_s.strip.downcase.delete_prefix("https://").delete_suffix("/").presence
    end

    def self.enabled?
      default_host.present?
    end

    # What a shortened link counts as on a network that counts what it shows.
    def self.url_length(host)
      "https://#{host}/".length + CODE_LENGTH
    end
  end
end
