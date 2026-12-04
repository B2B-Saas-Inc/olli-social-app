# frozen_string_literal: true

module Slack
  # The olli connection a signed command or interaction acts through. The request
  # acts as the member who connected Slack, so it is held to what the web API
  # holds that member to: an account that is not disabled, an active membership
  # of the workspace (superadmins included, as for integrations), and a
  # subscription that permits use.
  class Connection
    # Nil when no connection names the team. Of one workspace's connections, the
    # earliest that may act is used, so a colleague's own connection covers for a
    # member who lost access. A refusal never moves the request to another
    # workspace connected to the same team.
    def self.for_team(team_id)
      matches = Integration.where(platform: "slack", status: :active)
                           .order(:connected_at, :created_at)
                           .select { |i| i.platform_settings&.dig("team_id") == team_id }
      return if matches.empty?

      candidates = matches.select { |i| i.workspace_id == matches.first.workspace_id }.map { |i| new(i) }
      candidates.find { |c| c.refusal.nil? } || candidates.first
    end

    attr_reader :integration

    def initialize(integration)
      @integration = integration
    end

    # What to tell Slack when the request may not act; nil when it may.
    def refusal
      return @refusal if defined?(@refusal)

      @refusal = if !member_has_access?
                   member_refusal
                 elsif !subscription_permits_use?
                   billing_refusal
                 end
    end

    private

    def member_has_access?
      user = integration.user
      user.disabled_at.blank? && user.member_of?(integration.workspace)
    end

    # As in Billable, a workspace with no subscription record is let through.
    def subscription_permits_use?
      subscription = integration.workspace.workspace_subscription
      subscription.nil? || subscription.permits_use?
    end

    # Anyone in the Slack team can read this, so it does not say which of the
    # reasons applies to the person.
    def member_refusal
      "The person who connected olli to Slack no longer has access to this olli workspace, so olli can't do that. " \
        "A workspace admin can disconnect Slack and connect it again: " \
        "#{ENV.fetch("FRONTEND_URL")}/settings?tab=integrations"
    end

    def billing_refusal
      "This olli workspace needs an active subscription, so olli can't do that. " \
        "Update billing: #{ENV.fetch("FRONTEND_URL")}/billing"
    end
  end
end
