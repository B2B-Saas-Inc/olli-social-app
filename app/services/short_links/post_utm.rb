# frozen_string_literal: true

module ShortLinks
  # One post's own values for some UTM parameters, set in Compose's Advanced
  # tab. They sit over the workspace's (Utm) for that post only.
  module PostUtm
    # Only known parameters, each with its value and override.
    def self.normalize(given)
      given = given.to_unsafe_h if given.respond_to?(:to_unsafe_h)
      return {} unless given.is_a?(Hash)

      given.stringify_keys.slice(*Utm::PARAMETERS).filter_map do |name, own|
        own = own.to_unsafe_h if own.respond_to?(:to_unsafe_h)
        next unless own.is_a?(Hash)

        own = own.stringify_keys
        [name, { "value" => own["value"].to_s.strip.first(Utm::MAX_TEMPLATE), "override" => [true, "true"].include?(own["override"]) }]
      end.to_h
    end

    # The workspace's parameters with a post's own values over them.
    def self.effective(workspace_settings, post_overrides)
      workspace_settings.merge(normalize(post_overrides))
    end
  end
end
