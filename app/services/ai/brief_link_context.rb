# frozen_string_literal: true

module Ai
  class BriefLinkContext
    include PublicWebFetch

    def call(*fields)
      urls = []
      fields.each do |field|
        field.to_s.scan(%r{https?://[^\s<>"'`\[\]]+}i) do |match|
          next if match.bytesize > 4096

          url = match.sub(/[.,;:!?]+\z/, "")
          excess = url.count(")") - url.count("(")
          url = url.delete_suffix(")" * [excess, url[/\)*\z/].size].min) if excess.positive?
          urls << url unless urls.include?(url)
          break if urls.size == 3
        end
        break if urls.size == 3
      end
      urls.map { |url| { url: url, text: excerpt(url) } }
    end

    private

    def excerpt(url)
      Timeout.timeout(3) do
        _, doc = download_html(url)
        doc.css("script, style, noscript, template, nav, header, footer, aside, form, [hidden], [aria-hidden='true']").remove
        content = doc.at_css("article") || doc.at_css("main") || doc.at_css("body")
        content.xpath(".//text()").map(&:text).join(" ").squish.first(4000).presence if content
      end
    rescue PublicWebFetch::Unavailable, Timeout::Error
      nil
    end
  end
end
