# frozen_string_literal: true

module Ai
  # The avatar's short-link tools: the workspace's settings and the clicks on its
  # links. Settings change through ShortLinks::SettingsUpdate, as in Settings >
  # Links, so the admin and plan checks are the endpoint's.
  class LinkTools
    SETTINGS_DESCRIPTION = "Read the workspace's short-link and UTM settings: whether new posts shorten links by " \
                           "default, the host links use, the UTM parameters added to each link, and the " \
                           "workspace's own short-link domains. Own domains need the Team plan."

    UPDATE_DESCRIPTION = "Change the workspace's short-link settings (admins only): shorten_by_default, domain_id " \
                         "(an active domain from get_link_settings, or an empty string for Olli's domain; own " \
                         "domains need the Team plan) and utm, an object of UTM parameters such as " \
                         "{\"utm_medium\": {\"value\": \"social\", \"override\": true}}. Only the keys sent change. " \
                         "Adding a domain needs DNS steps: send the user to Settings > Links."

    CLICKS_DESCRIPTION = "Read clicks on the workspace's short links: totals, clicks by network and device, and " \
                         "each link with its clicks and the post it is in. Bot clicks are counted apart. Filter " \
                         "by since (YYYY-MM-DD), calendar_event_id or network."

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def settings(_input = {})
      domains = @workspace.short_link_domains.purpose_short_links.where.not(status: "retired").order(:created_at)
      ShortLinks::Settings.new(@workspace).as_json.merge(
        domains: domains.map { |domain| { id: domain.id, hostname: domain.hostname, status: domain.status } }
      )
    end

    def update(input)
      return { success: false, error: "Only a workspace admin can change link settings." } unless WorkspacePolicy.new(@user, @workspace).update?

      given = input.to_h.stringify_keys.slice("shorten_by_default", "domain_id", "utm")
      return { success: false, error: "Send shorten_by_default, domain_id or utm." } if given.empty?

      result = ShortLinks::SettingsUpdate.new(@workspace).call(given)
      case result.status
      when :ok then { success: true, settings: settings }
      when :plan_required then FeatureGate.new(workspace: @workspace, user: @user).plan_refusal(:branded_short_links)
      else { success: false, error: result.message, details: result.details }.compact
      end
    end

    def clicks(input)
      since = nil
      if input[:since].present?
        since = VisitorSession.parse_since(input[:since].to_s)
        return { success: false, error: "since must be a date such as 2026-12-01." } unless since
      end

      ShortLinks::Stats.new(@workspace, since: since, calendar_event_id: input[:calendar_event_id],
                                        network: input[:network], limit: input[:limit] || 20).as_json
    end
  end
end
