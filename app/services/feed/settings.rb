# frozen_string_literal: true

module Feed
  # The three approval settings (spec 6.1), kept in workspaces.settings["feed"].
  # Each is on unless an admin turned it off.
  class Settings
    KEYS = {
      "approve_company_posts" => "Company page posts are approved at once",
      "hold_member_posts" => "Members' own posts wait for an admin",
      "hold_rss_items" => "RSS items wait for an admin"
    }.freeze

    def initialize(workspace)
      @workspace = workspace
    end

    def to_h
      stored = (@workspace.settings || {}).fetch("feed", {})
      KEYS.keys.index_with { |key| stored.key?(key) ? stored[key] == true : true }
    end

    def [](key) = to_h.fetch(key.to_s)

    # Changes only the keys given. Unknown keys are ignored.
    def update!(changes)
      changes = changes.to_h.stringify_keys.slice(*KEYS.keys)
      cast = changes.transform_values { |value| ActiveModel::Type::Boolean.new.cast(value) == true }
      settings = (@workspace.settings || {}).deep_dup
      settings["feed"] = to_h.merge(cast)
      @workspace.update!(settings: settings)
      to_h
    end
  end
end
