# frozen_string_literal: true

class CompanyMailbox < ApplicationRecord
  belongs_to :workspace
  belongs_to :social_account
  has_many :company_conversations, dependent: :delete_all
  PLATFORMS = %w[facebook instagram twitter linkedin bluesky threads youtube].freeze
  # Networks whose API serves a member's own profile. Instagram means a creator
  # or business account. Facebook profiles, private Instagram accounts and
  # LinkedIn members have no inbox API.
  PERSONAL = %w[bluesky instagram threads youtube].freeze
  # channel => network => [scopes to read, further scopes to reply]
  CHANNELS = {
    "messages" => {
      "facebook" => [%w[pages_messaging], []], "instagram" => [%w[instagram_manage_messages], []],
      "twitter" => [%w[dm.read], %w[dm.write]], "bluesky" => [%w[transition:chat.bsky], []]
    },
    "comments" => {
      "facebook" => [%w[pages_read_engagement pages_read_user_content], %w[pages_manage_engagement]],
      "instagram" => [%w[instagram_basic instagram_manage_comments], []],
      "linkedin" => [%w[r_organization_social_feed], %w[w_organization_social_feed]],
      # Replies are read from Bluesky's public AppView and written with the publishing grant.
      "bluesky" => [[], []],
      "threads" => [%w[threads_read_replies threads_manage_mentions], %w[threads_manage_replies threads_content_publish]],
      "youtube" => [%w[https://www.googleapis.com/auth/youtube.readonly], %w[https://www.googleapis.com/auth/youtube.force-ssl]]
    }
  }.freeze
  ID_KEYS = { "twitter" => "user_id", "threads" => "user_id", "youtube" => "channel_id", "bluesky" => "did" }.freeze

  # Scopes to ask for when the owner authorizes inbox access.
  def self.requested(account)
    CHANNELS.flat_map do |channel, networks|
      read, write = networks[account.platform]
      next [] unless read && offered?(account, channel, "read")

      read + (offered?(account, channel, "write") ? write : [])
    end.uniq
  end

  # Private messages need the operator's word that the provider has approved
  # the app for them: an exact SocialAccount UUID, or a network name once the
  # whole network is approved. Publishing grants cannot opt in a mailbox.
  def self.approved?(account, capability)
    list = ENV.fetch("COMPANY_DM_#{capability.upcase}_ACCOUNTS", "").split(",").map(&:strip)
    list.include?(account.id) || list.include?(account.platform)
  end

  # Comments are public, so the member's own grant is enough.
  def self.offered?(account, channel, capability)
    return false unless supported?(account) && CHANNELS.dig(channel, account.platform)

    channel == "comments" || approved?(account, capability)
  end

  # A company account, or a member's own profile on a network that has an API for one.
  def self.supported?(account)
    account.account_type == "organization" || PERSONAL.include?(account.platform)
  end

  # Channels this account can read right now.
  def self.channels(account)
    scopes = account.integration.scopes.to_a
    CHANNELS.keys.select do |channel|
      offered?(account, channel, "read") && (CHANNELS[channel][account.platform].first - scopes).empty?
    end
  end

  def self.eligible?(account)
    key = ID_KEYS[account.platform]
    supported?(account) && owned?(account) &&
      account.connected? && account.user.disabled_at.nil? && account.integration.workspace_id == account.workspace_id &&
      account.integration.platform == account.platform && account.integration.user_id == account.user_id &&
      channels(account).any? &&
      (account.platform != "facebook" || account.access_token.present?) &&
      (!key || account.integration.platform_settings.to_h[key].to_s == account.external_id)
  end

  # A company account must be the workspace's chosen page for its network.
  def self.owned?(account)
    account.account_type != "organization" ||
      Social::CompanyPages.new(account.workspace).chosen[account.platform] == account.external_id
  end

  def personal?
    social_account.account_type != "organization"
  end

  def enabled?
    a = social_account
    flags = FeatureFlagService.flags_for(workspace: workspace, user: nil)
    a.workspace_id == workspace_id && a.platform == platform && a.external_id == external_id &&
      %w[social_inbox company_social_inbox].all? { |key| flags[key] == true } &&
      workspace.workspace_subscription&.permits_use? != false && self.class.eligible?(a) && (!personal? || owner_only?)
  end

  # A member's own mailbox is read by that member and nobody else.
  def owner_only?
    own = workspace.workspace_memberships.active_members.where(user_id: social_account.user_id).pluck(:id)
    own.one? && readers == own && (responders - own).empty?
  end

  def channels
    self.class.channels(social_account)
  end

  # Whether a reply can go out on the channel, or on any channel when none is named.
  def writable?(channel = nil)
    account = social_account
    (channels & [channel || CHANNELS.keys].flatten).any? do |name|
      self.class.offered?(account, name, "write") && (CHANNELS[name][platform].last - account.integration.scopes.to_a).empty?
    end
  end

  def adapter
    CompanyInbox::Channels.new(self)
  end
end
