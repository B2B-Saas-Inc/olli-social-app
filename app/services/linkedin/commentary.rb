# frozen_string_literal: true

module Linkedin
  # LinkedIn returns a post's text in its "little text" format: a tag is
  # @[Name](urn:li:...), a hashtag can be {hashtag|\#|Name}, and reserved
  # characters are escaped with a backslash. Olli shows posts as people read
  # them on LinkedIn: the tag as its name, the hashtag as #Name, no backslashes.
  module Commentary
    MENTION = /@\[((?:\\.|[^\\\]])*)\]\(urn:li:[a-zA-Z]+:[^)\s]+\)/
    HASHTAG = /\{hashtag\|\\?#\|((?:\\.|[^\\}])*)\}/
    ESCAPED = /\\([|{}@\[\]()<>\\*_~#])/
    TOKEN = Regexp.union(MENTION, HASHTAG, ESCAPED)

    def self.plain(text)
      return text if text.nil?

      text.to_s.gsub(TOKEN) do
        match = Regexp.last_match
        if match[1] then unescape(match[1])
        elsif match[2] then "##{unescape(match[2])}"
        else match[3]
        end
      end
    end

    def self.unescape(text)
      text.gsub(/\\(.)/, '\1')
    end
  end
end
