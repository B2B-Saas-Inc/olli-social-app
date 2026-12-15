# frozen_string_literal: true

module Geo
  # The country an IP address is in, from a local MaxMind-format database
  # (DB-IP Lite country, or GeoLite2 Country). The address is looked up in
  # memory and never stored; only the two-letter code is.
  #
  # Without the database file every lookup answers nil, so reports show
  # "Unknown" instead of failing.
  module Country
    DEFAULT_PATH = Rails.root.join("db/geo/country.mmdb").to_s

    @mutex = Mutex.new
    @reader = nil
    @loaded_path = nil

    def self.path
      ENV["GEOIP_DATABASE_PATH"].presence || DEFAULT_PATH
    end

    def self.available?
      !reader.nil?
    end

    # "US", "GB" and so on, or nil.
    def self.lookup(ip)
      return if ip.blank? || reader.nil?

      record = reader.get(ip.to_s)
      code = record.is_a?(Hash) ? record.dig("country", "iso_code") : nil
      code.to_s.upcase.presence if code.to_s.match?(/\A[A-Za-z]{2}\z/)
    rescue ArgumentError, MaxMind::DB::InvalidDatabaseError
      nil
    end

    def self.reset!
      @mutex.synchronize { @reader = @loaded_path = nil }
    end

    def self.reader
      @mutex.synchronize do
        return @reader if @loaded_path == path

        @loaded_path = path
        @reader = File.file?(path) ? MaxMind::DB.new(path, mode: MaxMind::DB::MODE_MEMORY) : nil
      rescue StandardError => e
        Rails.logger.warn("[Geo::Country] Could not read #{path}: #{e.class}")
        @reader = nil
      end
    end
    private_class_method :reader
  end
end
