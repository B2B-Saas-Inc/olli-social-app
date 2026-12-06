# frozen_string_literal: true

module Ai
  # The avatar's publish tools, shared by AvatarToolRegistry and AvatarTools, and
  # the one confirmation step for everything the avatar sends.
  #
  # Publishing is outward-facing, so a post only goes to an account the user may
  # publish to, every result names that account, and when more than one account
  # qualifies nothing is prepared until the caller picks one. Nothing is ever
  # sent in the turn that writes it. New text for a post already scheduled, and a
  # LinkedIn reply, wait in the same way: see PendingPublication.
  class SocialPublishing
    include PublishPreview
    include ScheduledRewrites
    include LinkedinReplies
    include DraftVersions
    include PreparedXPosts

    PLATFORMS = %w[linkedin twitter facebook instagram].freeze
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

    CONFIRM_DESCRIPTION = "Carry out what you prepared in your previous reply: publish the new post or posts, " \
                          "save the new text of a scheduled post, or send the LinkedIn reply. Call it only " \
                          "when the user's latest " \
                          "message confirms it, for example \"publish\" or \"confirm\". If they ask for any " \
                          "change, prepare it again instead."

    REWRITE_RULE = "New text for an event that publishes to a social account is not saved at once: the user " \
                   "is shown the exact text under your reply. Ask them to reply \"confirm\", then call " \
                   "confirm_publish."

    NEEDS_CONVERSATION = "Publishing from the assistant needs a chat conversation, so the user can check " \
                         "the post and confirm it."

    ACCOUNT_PARAMETER = "UUID of the account to publish as, from the accounts this tool returns. " \
                        "Required when more than one account qualifies."
    MEDIA_PARAMETER = "UUID of an image asset to attach. Instagram requires a JPEG image."
    PLATFORM_PARAMETER = "Network to post to (default: linkedin). twitter is X."

    # Whether these changes would alter what a publishing event sends.
    def self.rewrite?(event, attrs)
      event.auto_publish? && attrs.key?(:content) && attrs[:content].to_s != event.content.to_s
    end

    # Moving a publishing event to another time, which can mean now, would publish
    # it without the confirmation the publish tools require. Returns a failure, or nil.
    def self.calendar_change_refusal(event, fields)
      return unless event.auto_publish?
      return { success: false, error: "Edit this network’s post in the Calendar." } if PLATFORMS.exclude?(event.platform)
      return unless fields.map(&:to_s).intersect?(%w[platform scheduled_for])

      { success: false, error: "This event publishes automatically. Change its time or network in the Calendar." }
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
      return failure("This draft is written for #{platform.titleize}, which cannot be published to.") if platform && PLATFORMS.exclude?(platform)

      result = publish(input, platform: platform, content: draft.content, campaign: draft.workspace_campaign,
                              draft: draft)
      result[:draft_id] = draft.id if result[:success]
      result
    end

    # input: :content, and optionally :platform, :social_account_id,
    # :media_asset_id and :campaign_id.
    def direct_post(input)
      platform = input[:platform].presence || DEFAULT_DIRECT_POST_PLATFORM
      return failure("Unknown platform: #{platform}") if PLATFORMS.exclude?(platform)

      campaign = @workspace.campaigns.find_by(id: input[:campaign_id]) if input[:campaign_id].present?
      return failure("Campaign not found with ID: #{input[:campaign_id]}") if input[:campaign_id].present? && !campaign

      publish(input, platform: platform, content: input[:content], campaign: campaign)
    end

    # Carries out what the user has just confirmed.
    def confirm_publish(_input = {})
      return failure(NEEDS_CONVERSATION) unless @pending

      posts, reason = @pending.take
      return failure(reason) if reason

      confirmed(posts.map { |post| carry_out(post) })
    end

    def preview_shown!
      @pending&.shown!
    end

    private

    # platform: nil accepts an account on any network. A draft posts its version
    # for the network of the account chosen.
    def publish(input, platform:, content:, campaign:, draft: nil)
      replaced = REPLACED_PARAMETERS.select { |name| input[name].present? }
      return failure("#{replaced.join(" and ")} no longer applies. Choose the account with social_account_id.") if replaced.any?

      media_asset = @workspace.assets.find_by(id: input[:media_asset_id]) if input[:media_asset_id].present?
      return failure("Asset not found with ID: #{input[:media_asset_id]}") if input[:media_asset_id].present? && !media_asset

      return failure(NEEDS_CONVERSATION) unless @pending

      account, problem = choose_account(input[:social_account_id], platform)
      return problem if problem

      post = { content: content, replies: [], media_asset: media_asset }
      post = draft_post(draft, account, media_asset) if draft
      return failure(DraftVersions::FILE_REMOVED) unless post

      prepare(account, **post, campaign: campaign, draft_id: draft&.id)
    rescue Social::Composer::Invalid => e
      failure(e.message, details: e.details)
    end

    def prepare(account, content:, replies:, media_asset:, campaign:, draft_id:)
      composer.check(account_ids: [account.id], content: content, media_asset: media_asset, campaign: campaign,
                     versions: thread_version(account, replies))
      return failure(Social::XDuplicate::MESSAGE) if repeats_a_prepared_x_post?(account, content)

      @pending.add("account_id" => account.id, "content" => content.to_s, "media_asset_id" => media_asset&.id,
                   "replies" => replies.presence, "campaign_id" => campaign&.id, "draft_id" => draft_id)

      {
        success: true,
        published: false,
        confirmation_required: true,
        account: summary(account),
        preview: { content: content.to_s, replies: replies.presence,
                   media_asset: media_asset && { id: media_asset.id, name: media_asset.name } }.compact,
        message: "Nothing has been published. The post to #{describe(account)} is shown to the user under " \
                 "your reply. Ask them to reply \"publish\" to send it, and end your turn."
      }
    end

    def carry_out(post)
      case post["kind"]
      when "rewrite" then save_rewrite(post)
      when LinkedinReplies::KIND then deliver_reply(post)
      else send_post(post)
      end
    end

    # Sends one confirmed post, checking the account and files again.
    def send_post(post)
      account = SocialAccount.available_to(@user, @workspace).includes(:integration).find_by(id: post["account_id"], platform: PLATFORMS)
      return failure("That account is no longer available to you.") unless account
      return failure("#{describe(account)} is disconnected. Reconnect it in Settings, then try again.") unless account.connected?

      media_asset = @workspace.assets.find_by(id: post["media_asset_id"]) if post["media_asset_id"]
      return failure("The image for the post to #{describe(account)} was removed.") if post["media_asset_id"] && !media_asset

      event = composer.call(account_ids: [account.id], content: post["content"], media_asset: media_asset,
                            campaign: post["campaign_id"] && @workspace.campaigns.find_by(id: post["campaign_id"]),
                            versions: thread_version(account, post["replies"])).first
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

    def composer
      Social::Composer.new(workspace: @workspace, user: @user)
    end

    # Returns [account, nil] or [nil, failure].
    def choose_account(id, platform)
      Social::AccountSync.backfill_linkedin(@workspace)
      available = SocialAccount.destinations_for(@user, @workspace).includes(:integration, :user)
                               .where(platform: PLATFORMS).order(:platform, :account_type, :name).to_a
      candidates = platform ? available.select { |account| account.platform == platform } : available
      network = platform ? "#{network_name(platform)} " : ""

      account = if id.present?
                  candidates.find { |candidate| candidate.id == id }
                elsif candidates.one?
                  candidates.first
                end

      return [nil, unchosen(id, platform, network, candidates)] unless account
      return [nil, failure("#{describe(account)} is disconnected. Reconnect it in Settings, then try again.")] unless account.connected?

      [account, nil]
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
