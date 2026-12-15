# frozen_string_literal: true

module ShortLinks
  # The hostnames short links are served on, and the route constraint that
  # sends their requests to ShortLinkRedirectsController.
  module Hosts
    TTL = 60.seconds
    @cache = nil
    @mutex = Mutex.new

    # Workspaces' own domains that serve links: active ones, and retired ones
    # that still have links in posts.
    def self.custom
      @mutex.synchronize do
        if @cache.nil? || @cache[:at] < TTL.ago
          hosts = ShortLinkDomain.serving.pluck(:hostname).to_set(&:downcase)
          @cache = { at: Time.current, hosts: hosts }
        end
        @cache[:hosts]
      end
    end

    def self.reset!
      @mutex.synchronize { @cache = nil }
    end

    def self.serves?(host)
      host = host.to_s.downcase
      return false if host.empty?

      host == Config.default_host || custom.include?(host)
    end

    def self.matches?(request)
      serves?(request.host)
    end
  end
end
