# frozen_string_literal: true

class CompanyMailbox < ApplicationRecord
  belongs_to :workspace
  belongs_to :social_account
  has_many :company_conversations, dependent: :delete_all
  PLATFORMS = %w[facebook instagram twitter linkedin bluesky threads youtube].freeze
  SCOPES = { "facebook" => "pages_messaging", "instagram" => "instagram_manage_messages", "twitter" => "dm.read" }.freeze

  # Operator attests the exact account's approved API access, app review,
  # token flow and subscriptions. Publishing grants cannot opt in a mailbox.
  def self.approved?(account, capability)
    ENV.fetch("COMPANY_DM_#{capability.upcase}_ACCOUNTS", "").split(",").include?(account.id)
  end

  def self.eligible?(account)
    scope = SCOPES[account.platform]
    scope && approved?(account, "read") && account.account_type == "organization" &&
      account.connected? && account.user.disabled_at.nil? && account.integration.workspace_id == account.workspace_id &&
      account.integration.platform == account.platform && account.integration.user_id == account.user_id &&
      account.integration.scopes.to_a.include?(scope) &&
      Social::CompanyPages.new(account.workspace).chosen[account.platform] == account.external_id &&
      (account.platform != "facebook" || account.access_token.present?) &&
      (account.platform != "twitter" || account.integration.platform_settings.to_h["user_id"].to_s == account.external_id)
  end

  def enabled?
    a = social_account
    flags = FeatureFlagService.flags_for(workspace: workspace, user: nil)
    a.workspace_id == workspace_id && a.platform == platform && a.external_id == external_id &&
      %w[social_inbox company_social_inbox].all? { |key| flags[key] == true } &&
      workspace.workspace_subscription&.permits_use? != false && self.class.eligible?(a)
  end

  def writable?
    self.class.approved?(social_account, "write") &&
      (platform != "twitter" || social_account.integration.scopes.to_a.include?("dm.write"))
  end

  def adapter
    platform == "twitter" ? CompanyInbox::X.new(self) : CompanyInbox::MetaGraph.new(self)
  end
end
