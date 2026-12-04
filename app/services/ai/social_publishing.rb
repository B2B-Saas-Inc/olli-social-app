# frozen_string_literal: true

module Ai
  # The avatar's publish tools, shared by AvatarToolRegistry and AvatarTools.
  #
  # Publishing is outward-facing, so a post only goes to an account the user may
  # publish to, every result names that account, and when more than one account
  # qualifies nothing is sent until the caller picks one.
  class SocialPublishing
    DEFAULT_DIRECT_POST_PLATFORM = "linkedin"

    # Parameters of the earlier tools. Ignoring them could post under a different
    # identity from the one the caller asked for.
    REPLACED_PARAMETERS = %i[integration_id author_type].freeze

    ACCOUNT_RULE = "If more than one account qualifies, nothing is published and the available accounts " \
                   "are returned: ask the user which one to use, then call again with its social_account_id. " \
                   "Always tell the user which account the post is going to."

    PUBLISH_DRAFT_DESCRIPTION = "Publish a saved draft immediately to a connected LinkedIn, X, Facebook " \
                                "or Instagram account. #{ACCOUNT_RULE}".freeze

    DIRECT_POST_DESCRIPTION = "Write and immediately publish a post in one step. Posts to LinkedIn unless " \
                              "platform says otherwise (twitter is X, plus facebook and instagram). " \
                              "#{ACCOUNT_RULE}".freeze

    ACCOUNT_PARAMETER = "UUID of the account to publish as, from the accounts this tool returns. " \
                        "Required when more than one account qualifies."
    MEDIA_PARAMETER = "UUID of an image asset to attach. Instagram requires a JPEG image."
    PLATFORM_PARAMETER = "Network to post to (default: linkedin). twitter is X."

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # input: :draft_id, and optionally :social_account_id and :media_asset_id.
    def publish_draft(input)
      draft = @workspace.drafts.find_by(id: input[:draft_id])
      return failure("Draft not found with ID: #{input[:draft_id]}") unless draft

      platform = draft.platform.presence
      return failure("This draft is written for #{platform.titleize}, which cannot be published to.") unless publishable?(platform)

      result = publish(input, platform: platform, content: draft.content, campaign: draft.workspace_campaign)
      result[:draft_id] = draft.id if result[:success]
      result
    end

    # input: :content, and optionally :platform, :social_account_id,
    # :media_asset_id and :campaign_id.
    def direct_post(input)
      platform = input[:platform].presence || DEFAULT_DIRECT_POST_PLATFORM
      return failure("Unknown platform: #{platform}") if SocialAccount::PLATFORMS.exclude?(platform)

      campaign = @workspace.campaigns.find_by(id: input[:campaign_id]) if input[:campaign_id].present?
      return failure("Campaign not found with ID: #{input[:campaign_id]}") if input[:campaign_id].present? && !campaign

      publish(input, platform: platform, content: input[:content], campaign: campaign)
    end

    private

    # A draft without a platform can go to any network.
    def publishable?(platform)
      platform.nil? || SocialAccount::PLATFORMS.include?(platform)
    end

    # platform: nil accepts an account on any network.
    def publish(input, platform:, content:, campaign:)
      replaced = REPLACED_PARAMETERS.select { |name| input[name].present? }
      return failure("#{replaced.join(" and ")} no longer applies. Choose the account with social_account_id.") if replaced.any?

      media_asset = @workspace.assets.find_by(id: input[:media_asset_id]) if input[:media_asset_id].present?
      return failure("Asset not found with ID: #{input[:media_asset_id]}") if input[:media_asset_id].present? && !media_asset

      account, problem = choose_account(input[:social_account_id], platform)
      return problem if problem

      event = Social::Composer.new(workspace: @workspace, user: @user).call(
        account_ids: [account.id], content: content, scheduled_for: nil,
        media_asset: media_asset, campaign: campaign
      ).first

      success(event, account)
    rescue Social::Composer::Invalid => e
      failure(e.message, details: e.details)
    end

    # Returns [account, nil] or [nil, failure].
    def choose_account(id, platform)
      Social::AccountSync.backfill_linkedin(@workspace)
      available = SocialAccount.available_to(@user, @workspace).includes(:integration, :user)
                               .order(:platform, :account_type, :name).to_a
      candidates = platform ? available.select { |account| account.platform == platform } : available
      network = platform ? "#{network_name(platform)} " : ""

      account = if id.present?
                  candidates.find { |candidate| candidate.id == id }
                elsif candidates.one?
                  candidates.first
                end

      return [nil, unchosen(id, network, candidates)] unless account
      return [nil, failure("#{describe(account)} is disconnected. Reconnect it in Settings, then try again.")] unless account.connected?

      [account, nil]
    end

    def unchosen(id, network, candidates)
      message = if candidates.empty?
                  "You have no #{network}account to publish to. Connect one in Settings > Integrations."
                elsif id.present?
                  "That account is not one of the #{network}accounts you can publish to."
                else
                  "More than one #{network}account is available. Ask the user which one to publish as, " \
                    "then call again with its social_account_id."
                end

      failure(message, available_accounts: candidates.map { |account| summary(account) })
    end

    def success(event, account)
      {
        success: true,
        account: summary(account),
        calendar_event: { id: event.id, status: event.status },
        message: "Publishing to #{describe(account)}. It may take a moment to appear; " \
                 "if it fails, the calendar shows why."
      }
    end

    def failure(message, extra = {})
      { success: false, error: message }.merge(extra)
    end

    def summary(account)
      {
        social_account_id: account.id,
        platform: account.platform,
        account_type: account.account_type,
        name: account.name,
        handle: account.handle,
        connected: account.connected?
      }
    end

    def describe(account)
      kind = account.account_type == "organization" ? "company account" : "personal profile"
      "#{account.name} (#{network_name(account.platform)} #{kind})"
    end

    def network_name(platform)
      Social::PostRules::NAMES.fetch(platform)
    end
  end
end
