# frozen_string_literal: true

module Figma
  # Feed tokens a designer writes in a Figma frame, so the imported template is
  # filled from an RSS item without binding each layer by hand: {{title}} and
  # the rest in a text layer's words or its layer name, and {{image}} in the
  # name of a picture-filled layer. docs/studio-feed-fields.md lists the tokens.
  module FeedTokens
    PATTERN = Studio::TemplateSchema::TOKEN_PATTERN
    TEXT_TOKENS = (Studio::TemplateSchema::FEED_TOKENS - ["image"]).freeze
    # What stands in for a token in the template's sample wording and names.
    SAMPLES = { "title" => "Title", "description" => "Description", "link" => "Link", "author" => "Author",
                "published_at" => "Date", "feed_name" => "Feed name", "image" => "Image" }.freeze

    module_function

    # +text+ as a text layer's binding, when it names a token text can take.
    def text_bind(text)
      value = text.to_s.strip
      value.slice(0, Studio::TemplateSchema::MAX_BIND) if names(value).intersect?(TEXT_TOKENS)
    end

    def image?(text)
      names(text).include?("image")
    end

    # +text+ with each token replaced by a readable word.
    def plain(text)
      text.to_s.gsub(PATTERN) { SAMPLES[Regexp.last_match(1).downcase] || Regexp.last_match(1).tr("_", " ").capitalize }
    end

    def names(text)
      text.to_s.scan(PATTERN).flatten.map(&:downcase)
    end
  end
end
