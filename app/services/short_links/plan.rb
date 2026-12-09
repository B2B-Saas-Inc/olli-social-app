# frozen_string_literal: true

module ShortLinks
  # Which links in one network's version of a post become short links, and
  # what the post then counts as. Nothing is created here.
  class Plan
    # Captions on Instagram do not link, so its links are left as they are.
    LONG_ON = %w[instagram].freeze
    PRIVATE_SUFFIXES = %w[.local .localhost .internal .lan .home .corp .test .invalid .example].freeze

    attr_reader :host

    # host: nil works out the workspace's host. link_settings: the post's
    # { "shorten" => bool, "skip" => [url] }, or nil for the workspace default.
    def initialize(workspace:, platform:, link_settings: nil, host: :workspace)
      @workspace = workspace
      @platform = platform.to_s
      @link_settings = self.class.normalize(link_settings)
      settings = Settings.new(workspace) if workspace
      @shorten = @link_settings.fetch("shorten") { settings ? settings.shorten_by_default? : true }
      @host = host == :workspace ? settings&.host : host
    end

    # What a request may send as a post's link_settings.
    PERMITTED = [:shorten, { skip: [], utm: Utm::PARAMETERS.index_with { %i[value override] } }].freeze

    def self.normalize(value)
      value = value.to_h.stringify_keys if value.respond_to?(:to_h)
      return {} unless value.is_a?(Hash)

      out = {}
      out["shorten"] = value["shorten"] != false && value["shorten"] != "false" if value.key?("shorten")
      out["skip"] = Array(value["skip"]).map(&:to_s).compact_blank.uniq.first(100) if value.key?("skip")
      if value.key?("utm")
        utm = PostUtm.normalize(value["utm"])
        out["utm"] = utm if utm.any?
      end
      out
    end

    def active?
      @host.present? && @shorten && LONG_ON.exclude?(@platform)
    end

    def shorten?(url)
      reason(url).nil?
    end

    # Why a link stays long, or nil when it is shortened.
    def reason(url)
      return :off unless active?
      return :skipped if Array(@link_settings["skip"]).include?(url)

      self.class.refusal(url)
    end

    # Why a link may never be shortened, whatever the post says.
    def self.refusal(url)
      return :too_long if url.length > Links::MAX_LENGTH

      uri = URI.parse(url)
      return :not_public unless uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.nil?
      return :not_public unless public_host?(uri.host.downcase)
      return :already_short if short_host?(uri.host.downcase)

      nil
    rescue URI::InvalidURIError
      :not_public
    end

    def self.public_host?(host)
      return false if host == "localhost" || host.exclude?(".") || PRIVATE_SUFFIXES.any? { |suffix| host.end_with?(suffix) }

      IPAddr.new(host.delete_prefix("[").delete_suffix("]"))
      false
    rescue IPAddr::InvalidAddressError
      true
    end

    def self.short_host?(host)
      host == Config.default_host || Hosts.custom.include?(host)
    end

    # The links this plan shortens, each once, in order.
    def shortened(texts)
      Array(texts).flat_map { |text| Links.find(text).map(&:url) }.uniq.select { |url| shorten?(url) }
    end

    # text as it will be counted: each shortened link at its short length.
    def counted_text(text)
      return text.to_s unless active?

      placeholder = "https://#{@host}/#{"x" * Config::CODE_LENGTH}"
      Links.replace(text) { |url| placeholder if shorten?(url) }
    end
  end
end
