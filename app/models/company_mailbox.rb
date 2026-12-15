# frozen_string_literal: true

class CompanyMailbox < ApplicationRecord
  belongs_to :workspace
  belongs_to :social_account
  has_many :company_conversations, dependent: :delete_all
  PLATFORMS = %w[facebook instagram twitter linkedin bluesky threads youtube].freeze
  READ = {
    "facebook" => %w[pages_messaging], "instagram" => %w[instagram_manage_messages], "twitter" => %w[dm.read],
    "bluesky" => %w[transition:chat.bsky], "threads" => %w[threads_read_replies threads_manage_mentions],
    "youtube" => %w[https://www.googleapis.com/auth/youtube.readonly]
  }.freeze
  WRITE = {
    "twitter" => %w[dm.write], "threads" => %w[threads_manage_replies threads_content_publish],
    "youtube" => %w[https://www.googleapis.com/auth/youtube.force-ssl]
  }.freeze
  ID_KEYS = { "twitter" => "user_id", "threads" => "user_id", "youtube" => "channel_id", "bluesky" => "did" }.freeze

  def self.requested(account)
    READ.fetch(account.platform) | (approved?(account, "write") ? WRITE.fetch(account.platform, []) : [])
  end

  # Operator attests the exact account's approved API access, app review,
  # token flow and subscriptions. Publishing grants cannot opt in a mailbox.
  def self.approved?(account, capability)
    ENV.fetch("COMPANY_DM_#{capability.upcase}_ACCOUNTS", "").split(",").include?(account.id)
  end

  def self.eligible?(account)
    scope = READ[account.platform]
    key = ID_KEYS[account.platform]
    scope && approved?(account, "read") && account.account_type == "organization" &&
      account.connected? && account.user.disabled_at.nil? && account.integration.workspace_id == account.workspace_id &&
      account.integration.platform == account.platform && account.integration.user_id == account.user_id &&
      (scope - account.integration.scopes.to_a).empty? &&
      Social::CompanyPages.new(account.workspace).chosen[account.platform] == account.external_id &&
      (account.platform != "facebook" || account.access_token.present?) &&
      (!key || account.integration.platform_settings.to_h[key].to_s == account.external_id)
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
      (WRITE.fetch(platform, []) - social_account.integration.scopes.to_a).empty?
  end

  def adapter
    case platform
    when "twitter" then CompanyInbox::X.new(self)
    when "facebook", "instagram" then CompanyInbox::MetaGraph.new(self)
    when "bluesky" then CompanyInbox::Bluesky.new(self)
    when "threads" then CompanyInbox::Threads.new(self)
    when "youtube" then CompanyInbox::Youtube.new(self)
    else raise ArgumentError, "Unsupported mailbox"
    end
  end
end
