# frozen_string_literal: true

module ShortLinks
  # Finds the links in a post's text. src/lib/shortLinks.ts follows the same
  # rule, and spec/fixtures/short_links/links.json holds the cases both pass.
  module Links
    PATTERN = %r{https?://[^\s<>"]+}i
    # Punctuation that ends a sentence rather than a link.
    TRAILING = /[.,;:!?'’”»]+\z/
    MAX_LENGTH = 2048

    Found = Struct.new(:url, :start, :finish, keyword_init: true)

    # Each link with its character offsets in text, in order.
    def self.find(text)
      text.to_s.to_enum(:scan, PATTERN).map do
        match = Regexp.last_match
        url = trim(match[0])
        start = match.begin(0)
        Found.new(url: url, start: start, finish: start + url.length)
      end
    end

    def self.trim(url)
      loop do
        trimmed = url.sub(TRAILING, "")
        # A closing bracket that opens nowhere in the link ends a phrase: "(see https://a.com/x)".
        trimmed = trimmed.delete_suffix(")") if trimmed.end_with?(")") && trimmed.count("(") < trimmed.count(")")
        return trimmed if trimmed == url

        url = trimmed
      end
    end

    # text with each link replaced by the block's result, or left as it is when
    # the block returns nil.
    def self.replace(text)
      text = text.to_s
      out = +""
      last = 0
      find(text).each do |link|
        out << text[last...link.start] << (yield(link.url) || link.url)
        last = link.finish
      end
      out << text[last..].to_s
    end
  end
end
