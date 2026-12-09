# frozen_string_literal: true

module BioPages
  # The hostnames that show a Link in bio page at their root: workspaces' own
  # Link in bio domains with a published page. Cached for a minute, like
  # ShortLinks::Hosts.
  module Hosts
    TTL = 60.seconds
    @cache = nil
    @mutex = Mutex.new

    def self.custom
      @mutex.synchronize do
        if @cache.nil? || @cache[:at] < TTL.ago
          hosts = ShortLinkDomain.purpose_bio_page.serving.joins(:bio_page).merge(BioPage.live).pluck(:hostname).to_set(&:downcase)
          @cache = { at: Time.current, hosts: hosts }
        end
        @cache[:hosts]
      end
    end

    def self.reset!
      @mutex.synchronize { @cache = nil }
    end
  end
end
