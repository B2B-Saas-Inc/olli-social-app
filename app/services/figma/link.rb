# frozen_string_literal: true

module Figma
  # A link to one frame in a Figma file, as "Copy link to selection" gives it:
  #   https://www.figma.com/design/<file key>/<name>?node-id=12-345
  # The address writes a node id with a dash where the API writes a colon.
  class Link
    HELP = "Paste a Figma link to one frame: in Figma, right-click the frame and choose Copy link to selection."
    HOSTS = %w[figma.com www.figma.com].freeze
    KINDS = %w[design file proto].freeze
    KEY = /\A[A-Za-z0-9]{10,64}\z/
    NODE = /\A\d+[:-]\d+\z/

    attr_reader :file_key, :node_id, :url

    # A Link, or nil when +raw+ is not a link to a frame.
    def self.parse(raw)
      uri = URI.parse(raw.to_s.strip)
      return nil unless uri.is_a?(URI::HTTPS) && HOSTS.include?(uri.host.to_s.downcase)

      kind, key, *rest = uri.path.to_s.split("/").compact_blank
      # A branch has its own key, which the API takes in place of the file's.
      key = rest[1] if rest[0] == "branch" && rest[1].to_s.match?(KEY)
      node = URI.decode_www_form(uri.query.to_s).to_h["node-id"].to_s
      return nil unless KINDS.include?(kind) && key.to_s.match?(KEY) && node.match?(NODE)

      new(file_key: key, node_id: node.tr("-", ":"))
    rescue URI::Error, ArgumentError
      nil
    end

    def initialize(file_key:, node_id:)
      @file_key = file_key
      @node_id = node_id
      @url = "https://www.figma.com/design/#{file_key}/?node-id=#{node_id.tr(":", "-")}"
    end
  end
end
