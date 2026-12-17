# frozen_string_literal: true

module Posting
  # Public holidays where a workspace is, for the scheduling agent. The
  # country comes from the workspace's time zone (America/Chicago is the
  # United States), and only national holidays are counted. A zone with no
  # country, such as UTC, or a country the holidays gem doesn't know, has none.
  class Holidays
    def initialize(workspace)
      @workspace = workspace
    end

    # The country's ISO code, such as "US", or nil.
    def country
      @country ||= self.class.country_for(@workspace.tz.tzinfo.name)
    end

    # { date => holiday name } for the days from..to.
    def between(from, to)
      return {} unless region

      ::Holidays.between(from.to_date, to.to_date, region, :observed)
                .each_with_object({}) { |holiday, days| days[holiday[:date]] ||= holiday[:name] }
    rescue ::Holidays::Error => e
      Rails.logger.warn("[Holidays] #{country}: #{e.message}")
      {}
    end

    def self.country_for(zone)
      zone_countries[zone]
    end

    # Every time zone, mapped to the country it belongs to.
    def self.zone_countries
      @zone_countries ||= TZInfo::Country.all.each_with_object({}) do |country, map|
        country.zone_identifiers.each { |zone| map[zone] ||= country.code }
      end
    end

    private

    def region
      return @region if defined?(@region)

      code = country&.downcase&.to_sym
      @region = code && ::Holidays.available_regions.include?(code) ? code : nil
    end
  end
end
