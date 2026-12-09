# frozen_string_literal: true

module Fly
  # Certificates for the API app's extra hostnames, through Fly's Machines API
  # (the same thing `fly certs add` does). Needs FLY_API_TOKEN, a token limited
  # to this app.
  class Certificates
    class NotConfigured < StandardError; end

    DEFAULT_HOST = "https://api.machines.dev"
    DEFAULT_APP = "olli-social-api"
    ISSUED = %w[active ready issued].freeze

    def self.configured?
      ENV["FLY_API_TOKEN"].present?
    end

    def initialize(token: ENV.fetch("FLY_API_TOKEN", nil), app: ENV.fetch("FLY_APP_NAME", DEFAULT_APP))
      raise NotConfigured, "FLY_API_TOKEN is not set" if token.blank?

      @app = app
      @connection = Social::Http.connection(headers: { "Authorization" => "Bearer #{token}", "Content-Type" => "application/json" },
                                            timeout: 15)
      @base = ENV.fetch("FLY_API_HOSTNAME", DEFAULT_HOST).delete_suffix("/")
    end

    # Adds the hostname and asks Let's Encrypt for its certificate.
    def add(hostname)
      parse(@connection.post(url("certificates/acme"), { hostname: hostname }.to_json))
    rescue Faraday::UnprocessableEntityError, Faraday::ConflictError
      # Already added: read what Fly has.
      status(hostname)
    end

    def status(hostname)
      parse(@connection.get(url("certificates/#{ERB::Util.url_encode(hostname)}")))
    end

    def remove(hostname)
      @connection.delete(url("certificates/#{ERB::Util.url_encode(hostname)}"))
      true
    rescue Faraday::ResourceNotFound
      true
    end

    def self.issued?(certificate)
      return true if ISSUED.include?(certificate["status"].to_s)

      Array(certificate["certificates"]).any? { |cert| ISSUED.include?(cert["status"].to_s) }
    end

    private

    def url(path)
      "#{@base}/v1/apps/#{ERB::Util.url_encode(@app)}/#{path}"
    end

    def parse(response)
      Social::Http.parse(response)
    end
  end
end
