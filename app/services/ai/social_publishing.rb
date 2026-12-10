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
    include AccountChoice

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
                                "or Instagram account. #{CONFIRMATION_RULE} #{ACCOUNT_RULE} #{AccountChoice::X_RULE}".freeze

    DIRECT_POST_DESCRIPTION = "Write a post and prepare it for publishing. Posts to LinkedIn unless " \
                              "platform says otherwise (twitter is X, plus facebook and instagram). " \
                              "#{CONFIRMATION_RULE} #{ACCOUNT_RULE} #{MentionTools::TAG_RULE} #{AccountChoice::X_RULE}".freeze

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
    MEDIA_PARAMETER = "UUID of an image or video asset to attach. Instagram requires a JPEG image. For a video " \
                      "with several sizes, pass its main asset: the size that fits the network is sent. To attach " \
                      "several images, use media_asset_ids instead."
    MEDIA_LIST_PARAMETER = "UUIDs of images to attach, in order, for a carousel or multi-image post (most: Bluesky 4, Facebook 10, " \
                           "others 20). A video goes alone, with media_asset_id. Replaces media_asset_id when both are given."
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

    # input: :draft_id, and optionally :social_account_id and :media_asset_id or
    # :media_asset_ids.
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
    # :media_asset_id or :media_asset_ids, and :campaign_id.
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

      ids = chosen_file_ids(input)
      files = @workspace.assets.where(id: ids).index_by(&:id)
      missing = ids.find { |id| !files.key?(id) }
      return failure("Asset not found with ID: #{missing}") if missing

      return failure(NEEDS_CONVERSATION) unless @pending

      account, problem = choose_account(input[:social_account_id], platform)
      return problem if problem

      # A file with several sizes sends the one that fits this network, as Compose does.
      fit = draft ? draft.fit_media_sizes : true
      chosen = ids.map { |id| { "asset_id" => Assets::SizeChoice.pick(account.platform, files[id], fit: fit).id } }
      post = { content: content, replies: [], media_items: chosen }
      post = draft_post(draft, account, ids.any? ? chosen : nil) if draft
      return failure(DraftVersions::FILE_REMOVED) unless post

      prepare(account, **post, campaign: campaign, draft_id: draft&.id)
    rescue Social::Composer::Invalid => e
      failure(e.message, details: e.details)
    end

    # media_asset_ids, or the older media_asset_id, as a list.
    def chosen_file_ids(input)
      ids = Array(input[:media_asset_ids]).map(&:to_s).compact_blank.uniq
      ids.presence || [input[:media_asset_id].presence].compact
    end

    def prepare(account, content:, replies:, media_items:, campaign:, draft_id:)
      composer.check(account_ids: [account.id], content: content, media_items: media_items, campaign: campaign,
                     versions: thread_version(account, replies))
      return failure(Social::XDuplicate::MESSAGE) if repeats_a_prepared_x_post?(account, content)

      files = @workspace.assets.where(id: Social::MediaList.asset_ids(media_items)).index_by(&:id)
      shown = media_items.filter_map { |item| files[item["asset_id"]]&.then { |file| { id: file.id, name: file.name } } }
      @pending.add("account_id" => account.id, "content" => content.to_s, "media_items" => media_items.presence,
                   "replies" => replies.presence, "campaign_id" => campaign&.id, "draft_id" => draft_id)

      {
        success: true,
        published: false,
        confirmation_required: true,
        account: summary(account),
        preview: { content: content.to_s, replies: replies.presence,
                   media_asset: shown.first, media_assets: (shown if shown.size > 1) }.compact,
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

      items = PublishPreview.media_items(post)
      removed = @workspace.assets.where(id: Social::MediaList.asset_ids(items)).count != items.size
      return failure("An image for the post to #{describe(account)} was removed.") if removed

      event = composer.call(account_ids: [account.id], content: post["content"], media_items: items,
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
      return [nil, x_refusal] if platform == "twitter" && !x_allowed?

      Social::AccountSync.backfill_linkedin(@workspace)
      available = SocialAccount.destinations_for(@user, @workspace).includes(:integration, :user)
                               .where(platform: PLATFORMS).order(:platform, :account_type, :name).to_a
      available, refusal = without_x(available, id)
      return [nil, refusal] if refusal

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
