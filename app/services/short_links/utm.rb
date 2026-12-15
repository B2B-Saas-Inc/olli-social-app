# frozen_string_literal: true

module ShortLinks
  # The UTM parameters a short link adds to where it goes. Each parameter's
  # value is text with any of FIELDS in braces, filled in per post.
  module Utm
    PARAMETERS = %w[utm_source utm_medium utm_campaign utm_term utm_content utm_marketing_tactic
                    utm_source_platform utm_creative_format utm_id].freeze

    FIELDS = {
      "network_company" => "Company behind the network: linkedin, x, meta, bluesky, google",
      "network" => "Network: linkedin, x, facebook, instagram, threads, bluesky, youtube",
      "account" => "Account the post is sent from",
      "campaign" => "Campaign name",
      "campaign_id" => "Campaign id",
      "post_id" => "Post id",
      "author" => "Member who wrote the post",
      "publish_date" => "Publish date, YYYY-MM-DD (UTC)",
      "workspace" => "Workspace",
      "link_id" => "A new UUID for each short link, so every link can be told apart"
    }.freeze

    DEFAULTS = {
      "utm_source" => "{network_company}",
      "utm_medium" => "organic",
      "utm_campaign" => "{campaign}",
      "utm_content" => "{post_id}",
      "utm_source_platform" => "{network}",
      "utm_id" => "{link_id}"
    }.freeze

    NETWORKS = { "linkedin" => "linkedin", "twitter" => "x", "facebook" => "facebook", "instagram" => "instagram",
                 "threads" => "threads", "bluesky" => "bluesky", "youtube" => "youtube" }.freeze
    COMPANIES = { "linkedin" => "linkedin", "twitter" => "x", "facebook" => "meta", "instagram" => "meta",
                  "threads" => "meta", "bluesky" => "bluesky", "youtube" => "google" }.freeze

    MAX_TEMPLATE = 200
    MAX_VALUE = 100
    TOKEN = /\{([a-z_]+)\}/

    # Every parameter with its value and whether it replaces a value already in
    # the link. Missing or unreadable settings fall back to DEFAULTS.
    def self.normalize(stored)
      stored = {} unless stored.is_a?(Hash)
      PARAMETERS.index_with do |name|
        own = stored[name]
        own = {} unless own.is_a?(Hash)
        value = own.key?("value") ? own["value"].to_s.strip.first(MAX_TEMPLATE) : DEFAULTS.fetch(name, "")
        { "value" => value, "override" => own["override"] == true }
      end
    end

    # Problems with settings an admin sent, or none.
    def self.errors(given)
      return ["Send the UTM settings as an object"] unless given.is_a?(Hash)

      given.flat_map do |name, own|
        next ["#{name} is not a UTM parameter we support"] unless PARAMETERS.include?(name)
        next ["#{name} needs a value and an override choice"] unless own.is_a?(Hash)

        value = own["value"].to_s
        unknown = value.scan(TOKEN).flatten - FIELDS.keys
        problems = []
        problems << "#{name} is longer than #{MAX_TEMPLATE} characters" if value.length > MAX_TEMPLATE
        problems << "#{name} uses unknown fields: #{unknown.join(", ")}" if unknown.any?
        problems
      end
    end

    # The values of FIELDS for one post.
    def self.values_for(event, published_at: Time.current)
      platform = event.social_account&.platform || event.platform
      {
        "network_company" => COMPANIES[platform],
        "network" => NETWORKS[platform],
        "account" => event.social_account&.name,
        "campaign" => event.campaign&.title,
        "campaign_id" => event.campaign_id,
        "post_id" => event.id,
        "author" => event.user&.full_name.presence || event.user&.email.to_s.split("@").first,
        "publish_date" => published_at.utc.to_date.iso8601,
        "workspace" => event.workspace&.slug
      }
    end

    def self.fill(template, values)
      template.gsub(TOKEN) { clean(values[Regexp.last_match(1)]) }.strip
    end

    # Field values are lowercase, with spaces as hyphens.
    def self.clean(value)
      value.to_s.strip.downcase.gsub(/\s+/, "-").first(MAX_VALUE)
    end

    # destination with the parameters added. A parameter already in the link
    # keeps its value unless that parameter overrides it. An empty value is
    # left out.
    def self.tag(destination, settings, values)
      uri = URI.parse(destination)
      existing = URI.decode_www_form(uri.query.to_s)
      present = existing.to_set(&:first)
      added = []
      settings.each do |name, own|
        value = fill(own["value"].to_s, values).first(MAX_VALUE)
        next if value.empty?
        next if present.include?(name) && !own["override"]

        existing.reject! { |key, _| key == name }
        added << [name, value]
      end
      return destination if added.empty?

      uri.query = URI.encode_www_form(existing + added)
      uri.to_s
    rescue URI::InvalidURIError, ArgumentError
      destination
    end
  end
end
