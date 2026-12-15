# frozen_string_literal: true

module Ai
  # Refusals for SocialPublishing#choose_account, which provides @workspace,
  # failure and summary. Posting to X is Team-only (Social::XAccess):
  # Social::Composer refuses it anyway, but this refuses earlier, with the
  # upgrade message, and keeps X accounts out of the choices.
  module AccountChoice
    X_RULE = "Posting to X needs the Team plan; on other plans this refuses with the upgrade message, which you " \
             "should pass on."

    private

    def x_allowed?
      return @x_allowed if defined?(@x_allowed)

      @x_allowed = Social::XAccess.allowed?(@workspace)
    end

    def x_refusal
      { success: false, error: Social::XAccess::MESSAGE, code: "feature_not_available", feature: "x_publishing",
        upgrade_url: FeatureGate::UPGRADE_URL }
    end

    # Returns [accounts, nil], or [nil, refusal] when the account asked for is on
    # X. A workspace that left the Team plan keeps its X accounts, but may not
    # post to them.
    def without_x(accounts, id)
      return [accounts, nil] if x_allowed?
      return [nil, x_refusal] if id.present? && accounts.any? { |account| account.id == id && account.platform == "twitter" }

      [accounts.reject { |account| account.platform == "twitter" }, nil]
    end

    def unchosen(id, platform, network, candidates)
      message = if candidates.empty? && company_page_undecided?(platform)
                  "A workspace admin has to choose this workspace's #{network}company page in " \
                    "Settings > Integrations before anyone can publish to it."
                elsif candidates.empty?
                  "You have no #{network}account to publish to. Connect one in Settings > Integrations."
                elsif id.present?
                  "That account is not one of the #{network}accounts you can publish to."
                else
                  "More than one #{network}account is available. Ask the user which one to publish as, " \
                    "then call again with its social_account_id."
                end

      failure(message, available_accounts: candidates.map { |account| summary(account) })
    end

    def company_page_undecided?(platform)
      undecided = Social::CompanyPages.new(@workspace).undecided
      platform ? undecided.include?(platform) : undecided.any?
    end
  end
end
