# frozen_string_literal: true

module Slack
  # The olli connection a signed command or interaction acts through. The request
  # acts as the member who connected Slack, so it is held to what the web API
  # holds that member to: an account that is not disabled, an active membership
  # of the workspace (superadmins included, as for integrations), and a
  # subscription that permits use.
  class Connection
    attr_reader :integration

    # A refusal given here stands in place of the checks below.
    def initialize(integration, refusal: nil)
      @integration = integration
      @refusal = refusal if refusal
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
        "#{WebAppLink.to("/settings?tab=integrations", workspace_id: integration.workspace_id)}"
    end

    def billing_refusal
      "This olli workspace needs an active subscription, so olli can't do that. " \
        "Update billing: #{WebAppLink.to("/billing", workspace_id: integration.workspace_id)}"
    end
  end
end
