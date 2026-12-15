# frozen_string_literal: true

module ShortLinks
  # A workspace's short-link choices, kept in workspaces.settings["short_links"]
  # and ["utm"]. Admins change them; every member's posts follow them.
  class Settings
    def initialize(workspace)
      @workspace = workspace
    end

    def stored
      value = @workspace.settings.to_h["short_links"]
      value.is_a?(Hash) ? value : {}
    end

    # Whether a new post shortens its links unless its author turns that off.
    def shorten_by_default?
      stored.fetch("shorten_by_default", true) != false
    end

    # The workspace's own domain chosen for new links, when its plan allows it.
    def domain
      id = stored["domain_id"]
      return if id.blank? || !DomainAccess.allowed?(@workspace)

      @workspace.short_link_domains.purpose_short_links.status_active.find_by(id: id)
    end

    # Where new links go: the chosen domain, or Olli's. Nil when shortening is
    # not set up at all.
    def host
      return unless Config.enabled?

      domain&.hostname || Config.default_host
    end

    def utm
      Utm.normalize(@workspace.settings.to_h["utm"])
    end

    def as_json(*)
      {
        enabled: Config.enabled?,
        default_host: Config.default_host,
        host: host,
        shorten_by_default: shorten_by_default?,
        domain_id: domain&.id,
        utm: utm,
        utm_fields: Utm::FIELDS,
        branded_domains_allowed: DomainAccess.allowed?(@workspace)
      }
    end
  end
end
