# frozen_string_literal: true

module Ai
  # The avatar's publish tools, shared by AvatarToolRegistry and AvatarTools.
  #
  # Publishing is outward-facing, so a post only goes to an account the user may
  # publish to, every result names that account, and when more than one account
  # qualifies nothing is prepared until the caller picks one. Nothing is ever
  # sent in the turn that writes it: see PendingPublication.
  class SocialPublishing
    DEFAULT_DIRECT_POST_PLATFORM = "linkedin"

    # Parameters of the earlier tools. Ignoring them could post under a different
    # identity from the one the caller asked for.
    REPLACED_PARAMETERS = %i[integration_id author_type].freeze

    ACCOUNT_RULE = "If more than one account qualifies, nothing is prepared and the available accounts " \
                   "are returned: ask the user which one to use, then call again with its social_account_id."

    CONFIRMATION_RULE = "This does not publish. It prepares the post, and the user is shown the exact text " \
                        "and account under your reply. Ask them to reply \"publish\" to send it. Never say " \
                        "it has been published until confirm_publish succeeds."

    PUBLISH_DRAFT_DESCRIPTION = "Prepare a saved draft for publishing to a connected LinkedIn, X, Facebook " \
                                "or Instagram account. #{CONFIRMATION_RULE} #{ACCOUNT_RULE}".freeze

    DIRECT_POST_DESCRIPTION = "Write a post and prepare it for publishing. Posts to LinkedIn unless " \
                              "platform says otherwise (twitter is X, plus facebook and instagram). " \
                              "#{CONFIRMATION_RULE} #{ACCOUNT_RULE}".freeze

    CONFIRM_DESCRIPTION = "Publish the post or posts prepared in your previous reply. Call it only when the " \
                          "user's latest message confirms them, for example \"publish\". If they ask for any " \
                          "change, prepare the post again instead."

    NEEDS_CONVERSATION = "Publishing from the assistant needs a chat conversation, so the user can check " \
                         "the post and confirm it."

    ACCOUNT_PARAMETER = "UUID of the account to publish as, from the accounts this tool returns. " \
                        "Required when more than one account qualifies."
    MEDIA_PARAMETER = "UUID of an image asset to attach. Instagram requires a JPEG image."
    PLATFORM_PARAMETER = "Network to post to (default: linkedin). twitter is X."

    # Changing what a publishing event sends, or when, would publish without the
    # confirmation the publish tools require. Returns a failure, or nil.
    def self.calendar_change_refusal(event, fields)
      return unless event.auto_publish? && fields.map(&:to_s).intersect?(%w[content platform scheduled_for])

      { success: false,
        error: "This event publishes automatically. Change its text, network or time in the Calendar." }
    end

    def initialize(workspace:, user:, conversation: nil, turn: nil)
      @workspace = workspace
      @user = user
      @pending = PendingPublication.new(conversation: conversation, turn: turn) if conversation && turn
    end

    # input: :draft_id, and optionally :social_account_id and :media_asset_id.
    def publish_draft(input)
      draft = @workspace.drafts.find_by(id: input[:draft_id])
      return failure("Draft not found with ID: #{input[:draft_id]}") unless draft

      platform = draft.platform.presence
      return failure("This draft is written for #{platform.titleize}, which cannot be published to.") unless publishable?(platform)

      result = publish(input, platform: platform, content: draft.content, campaign: draft.workspace_campaign,
                              draft_id: draft.id)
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

    # Sends what the user has just confirmed.
    def confirm_publish(_input = {})
      return failure(NEEDS_CONVERSATION) unless @pending

      posts, reason = @pending.take
      return failure(reason) if reason

      confirmed(posts.map { |post| send_post(post) })
    end

    # The markdown shown under the assistant's reply for posts prepared in this
    # turn, or nil. Written here so the person sees exactly what would be sent,
    # whatever the model wrote about it.
    def preview_notice
      posts = @pending&.posts_prepared_now
      return if posts.blank?

      previews = posts.map { |post| preview_block(post) }
      ask = posts.one? ? "Reply **publish** to send it" : "Reply **publish** to send them all"
      ["---", "**Not published yet.** This is exactly what will be posted:", *previews,
       "#{ask}, or tell me what to change."].join("\n\n")
    end

    def preview_shown!
      @pending&.shown!
    end

    private

    # A draft without a platform can go to any network.
    def publishable?(platform)
      platform.nil? || SocialAccount::PLATFORMS.include?(platform)
    end

    # platform: nil accepts an account on any network.
    def publish(input, platform:, content:, campaign:, draft_id: nil)
      replaced = REPLACED_PARAMETERS.select { |name| input[name].present? }
      return failure("#{replaced.join(" and ")} no longer applies. Choose the account with social_account_id.") if replaced.any?

      media_asset = @workspace.assets.find_by(id: input[:media_asset_id]) if input[:media_asset_id].present?
      return failure("Asset not found with ID: #{input[:media_asset_id]}") if input[:media_asset_id].present? && !media_asset

      return failure(NEEDS_CONVERSATION) unless @pending

      account, problem = choose_account(input[:social_account_id], platform)
      return problem if problem

      prepare(account, content: content, media_asset: media_asset, campaign: campaign, draft_id: draft_id)
    rescue Social::Composer::Invalid => e
      failure(e.message, details: e.details)
    end

    def prepare(account, content:, media_asset:, campaign:, draft_id:)
      composer.check(account_ids: [account.id], content: content, media_asset: media_asset, campaign: campaign)
      return failure(Social::XDuplicate::MESSAGE) if repeats_a_prepared_x_post?(account, content)

      @pending.add("account_id" => account.id, "content" => content.to_s, "media_asset_id" => media_asset&.id,
                   "campaign_id" => campaign&.id, "draft_id" => draft_id)

      {
        success: true,
        published: false,
        confirmation_required: true,
        account: summary(account),
        preview: { content: content.to_s, media_asset: media_asset && { id: media_asset.id, name: media_asset.name } },
        message: "Nothing has been published. The post to #{describe(account)} is shown to the user under " \
                 "your reply. Ask them to reply \"publish\" to send it, and end your turn."
      }
    end

    def repeats_a_prepared_x_post?(account, content)
      return false unless account.platform == "twitter"

      others = SocialAccount.where(id: @pending.posts_prepared_now.pluck("account_id"), platform: "twitter")
                            .where.not(external_id: account.external_id).ids
      @pending.posts_prepared_now.any? do |post|
        others.include?(post["account_id"]) &&
          Social::XDuplicate.normalize(post["content"]) == Social::XDuplicate.normalize(content)
      end
    end

    # Sends one confirmed post, checking the account and files again.
    def send_post(post)
      account = SocialAccount.available_to(@user, @workspace).includes(:integration).find_by(id: post["account_id"])
      return failure("That account is no longer available to you.") unless account
      return failure("#{describe(account)} is disconnected. Reconnect it in Settings, then try again.") unless account.connected?

      media_asset = @workspace.assets.find_by(id: post["media_asset_id"]) if post["media_asset_id"]
      return failure("The image for the post to #{describe(account)} was removed.") if post["media_asset_id"] && !media_asset

      event = composer.call(account_ids: [account.id], content: post["content"], media_asset: media_asset,
                            campaign: post["campaign_id"] && @workspace.campaigns.find_by(id: post["campaign_id"])).first
      success(event, account).merge({ draft_id: post["draft_id"] }.compact)
    rescue Social::Composer::Invalid => e
      failure(e.message, details: e.details)
    end

    def confirmed(results)
      return results.first if results.one?

      failed = results.reject { |result| result[:success] }
      {
        success: failed.empty?,
        posts: results,
        message: results.map { |result| result[:message] || result[:error] }.join(" ")
      }
    end

    def preview_block(post)
      account = SocialAccount.find_by(id: post["account_id"], workspace_id: @workspace.id)
      image = post["media_asset_id"] && @workspace.assets.find_by(id: post["media_asset_id"])
      # A fence longer than any run of backticks in the text keeps it literal.
      fence = "`" * [post["content"].scan(/`+/).map(&:length).max.to_i + 1, 3].max
      lines = ["**#{account ? describe(account) : "Unknown account"}**"]
      lines << "#{fence}text\n#{post["content"]}\n#{fence}" if post["content"].present?
      lines << "Image: #{image.name}" if image
      lines.join("\n\n")
    end

    def composer
      Social::Composer.new(workspace: @workspace, user: @user)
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
