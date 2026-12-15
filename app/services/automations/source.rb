# frozen_string_literal: true

module Automations
  # What a run starts from (spec 7.1 step 1): an RSS item, or a webhook body read
  # through the automation's field names. Always gives title, url, summary and
  # image_url.
  class Source
    class Missing < StandardError; end

    SECRET_KEYS = /secret|token|password|signature|api[_-]?key|authorization/i
    MAX_SUMMARY = 2_000

    attr_reader :title, :url, :summary, :image_url, :rss_feed_item

    def self.from_rss(item)
      new(title: item.title, url: item.url, summary: plain(item.description), image_url: item.og_image_url, rss_feed_item: item)
    end

    def self.from_payload(automation, payload)
      read = ->(name) { payload[automation.field_for(name)].presence&.to_s }
      new(title: read.call("title"), url: read.call("url"), summary: read.call("summary"), image_url: read.call("image_url"))
    end

    # The sample body Test uses for a webhook automation.
    def self.sample(automation)
      new(title: "Sample webhook: #{automation.name}", url: nil,
          summary: "A sample body sent by Test. The real post uses the fields your webhook sends.")
    end

    # The body as kept on the run, without anything that looks like a secret.
    def self.strip_secrets(payload)
      return {} unless payload.is_a?(Hash)

      payload.each_with_object({}) do |(key, value), kept|
        next if key.to_s.match?(SECRET_KEYS)

        kept[key.to_s] = value.is_a?(Hash) ? strip_secrets(value) : value
      end
    end

    def self.plain(html)
      ActionController::Base.helpers.strip_tags(html.to_s).squish.presence
    end

    def initialize(title:, url: nil, summary: nil, image_url: nil, rss_feed_item: nil)
      @title = title.to_s.squish.presence
      @url = url.to_s.strip.presence
      @summary = summary.to_s.squish.slice(0, MAX_SUMMARY).presence
      @image_url = image_url.to_s.strip.presence
      @rss_feed_item = rss_feed_item
    end

    def check!
      raise Missing, "The item has no title." if title.blank?
      raise Missing, "The url must start with http:// or https://." if url && !url.match?(%r{\Ahttps?://}i)
    end

    # The text the campaign prompt is given (spec 7.1 step 3): title, link and summary.
    def brief
      [title, url, summary].compact.join("\n\n")
    end
  end
end
