# frozen_string_literal: true

module Social
  # A post's files, in order, as stored in media_items:
  # [{ "asset_id" => uuid, "alt_text" => text }]. alt_text is left out when empty.
  module MediaList
    UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

    # The list as stored. Takes items with string or symbol keys, or bare ids.
    def self.normalize(items)
      return items unless items.is_a?(Array)

      items.map do |item|
        item = { "asset_id" => item } if item.is_a?(String)
        next item unless item.respond_to?(:to_h)

        item = item.to_h.stringify_keys
        { "asset_id" => item["asset_id"].to_s, "alt_text" => item["alt_text"].presence }.compact
      end
    end

    # Why the stored list cannot be kept, or nil.
    def self.problem(items)
      return "must be a list" unless items.is_a?(Array)
      return "holds at most #{MediaRules::MAX_ITEMS} files" if items.size > MediaRules::MAX_ITEMS

      valid = items.all? do |item|
        item.is_a?(Hash) && (item.keys - %w[asset_id alt_text]).empty? && item["asset_id"].to_s.match?(UUID) &&
          (!item.key?("alt_text") || (item["alt_text"].is_a?(String) && item["alt_text"].length <= MediaRules::MAX_ALT_TEXT))
      end
      return "must name each file once, with an image description of at most #{MediaRules::MAX_ALT_TEXT} characters" unless valid

      "can't name the same file twice" if asset_ids(items).uniq.size != items.size
    end

    def self.asset_ids(items)
      Array(items).pluck("asset_id")
    end

    # The workspace's assets for these items, in order. A file removed since is left out.
    def self.assets(workspace_id, items)
      ids = asset_ids(items)
      return [] if ids.empty? || workspace_id.nil?

      found = Asset.where(workspace_id: workspace_id, id: ids).includes(file_attachment: :blob).index_by(&:id)
      ids.filter_map { |id| found[id] }
    end

    # From API parameters: media: [{ asset_id:, alt_text: }]. nil when none were sent.
    def self.from_params(given)
      return nil if given.nil?
      raise ArgumentError, "media must be a list" unless given.is_a?(Array)

      given.map do |item|
        next item if item.is_a?(String)
        raise ArgumentError, "media must be a list of files" unless item.respond_to?(:permit)

        item.permit(:asset_id, :alt_text).to_h
      end
    end
  end
end
