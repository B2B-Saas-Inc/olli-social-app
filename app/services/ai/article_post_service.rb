# frozen_string_literal: true

module Ai
  # Generates a social media post from a given article URL.
  # Fetches and parses the article content, then builds a Gemini prompt.
  class ArticlePostService < BaseService
    FETCH_TIMEOUT = 10
    MAX_ARTICLE_CHARS = 3000

    # Reuse the same SSRF-blocked CIDRs defined in RssFeedService.
    BLOCKED_CIDRS = RssFeedService::BLOCKED_CIDRS

    class UnsafeUrlError < StandardError; end

    def initialize
      super(config_prefix: "generate")
    end

    # Fetches the article at +url+, extracts body text, and generates a social post.
    # Returns { content: String, tokens_used: Integer }
    def generate_from_article(url:, platform:, workspace:, user:, tone: "professional")
      validate_url!(url)

      title, body = fetch_article_content(url)
      prompt = build_prompt(title: title, body: body, platform: platform, tone: tone)

      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = with_fallback { |svc| svc.generate_text(prompt: prompt, max_tokens: 512, temperature: 0.7) }
      latency_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).round

      usage = log_usage(
        user: user,
        workspace: workspace,
        feature: "article_generate",
        input_tokens: result[:input_tokens] || estimate_tokens(prompt),
        output_tokens: result[:output_tokens] || estimate_tokens(result[:content]),
        latency_ms: latency_ms
      )

      { content: result[:content], tokens_used: usage[:input_tokens] + usage[:output_tokens] }
    end

    private

    def validate_url!(url)
      uri = URI.parse(url)

      unless uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)
        raise UnsafeUrlError, "URL must use HTTP or HTTPS scheme"
      end

      raise UnsafeUrlError, "URL host is missing" if uri.host.blank?

      resolved = IPSocket.getaddress(uri.host)
      ip = IPAddr.new(resolved)

      if BLOCKED_CIDRS.any? { |cidr| cidr.include?(ip) }
        raise UnsafeUrlError, "URL resolves to a private or reserved address: #{resolved}"
      end
    rescue SocketError
      raise UnsafeUrlError, "Unable to resolve host: #{uri&.host}"
    rescue IPAddr::InvalidAddressError
      raise UnsafeUrlError, "Invalid IP address encountered during SSRF check"
    end

    def fetch_article_content(url)
      conn = Faraday.new do |f|
        f.options.timeout = FETCH_TIMEOUT
        f.options.open_timeout = FETCH_TIMEOUT
      end
      response = conn.get(url)
      raise ProviderError, "Article returned HTTP #{response.status}" unless response.success?

      parse_article(response.body)
    rescue Faraday::Error => e
      raise ProviderError, "Failed to fetch article: #{e.message}"
    end

    def parse_article(html)
      doc = Nokogiri::HTML(html)

      title = doc.at_css("title")&.text&.strip.to_s

      # Remove non-content elements before extracting body text
      %w[nav footer aside header script style].each { |tag| doc.css(tag).remove }

      body = (doc.at_css("article") || doc.at_css("main") || doc.at_css("body"))
               &.text
               &.gsub(/\s+/, " ")
               &.strip
               .to_s
               .first(MAX_ARTICLE_CHARS)

      [title, body]
    end

    def build_prompt(title:, body:, platform:, tone:)
      char_limit = platform.to_s.downcase == "twitter" ? " Keep it under 280 characters." : ""
      <<~PROMPT
        Write an engaging #{tone} social media post for #{platform} about the following article.#{char_limit}
        Focus on the key insight or takeaway. Do not use emojis unless they add real value.

        Title: #{title}

        Article content:
        #{body}
      PROMPT
    end
  end
end
