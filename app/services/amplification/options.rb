# frozen_string_literal: true

module Amplification
  # What one member can do on each network of an amplified post, through their
  # own connected personal account. Only the account's owner ever acts with it,
  # and only when they ask (see Amplification::Request).
  class Options
    # Actions each network's API lets a person take on someone else's post.
    KINDS = {
      "linkedin" => %w[repost like comment],
      # X removed likes from self-serve API tiers, and lets an API reply only
      # to a post that mentions the replier.
      "twitter" => %w[repost],
      # Threads has no like endpoint; replies need permissions Olli lacks.
      "threads" => %w[repost],
      "bluesky" => %w[repost like comment]
    }.freeze
    # Facebook's and Instagram's APIs act only as Pages or business accounts,
    # never as a person. Reddit gives Olli no API, and bans coordinated votes
    # and posts, so members take part there by hand and in their own words.
    SELF_REPORT_ONLY = %w[facebook instagram reddit].freeze

    NETWORK_NAMES = { "linkedin" => "LinkedIn", "twitter" => "X", "threads" => "Threads", "bluesky" => "Bluesky",
                      "facebook" => "Facebook", "instagram" => "Instagram", "reddit" => "Reddit" }.freeze

    # accounts: the member's personal accounts in the workspace, when the
    # caller already loaded them for several posts (see .accounts_for).
    def initialize(user, post, accounts: nil)
      @user = user
      @post = post
      @workspace = post.workspace
      @accounts = accounts
    end

    def self.accounts_for(user, workspace)
      SocialAccount.status_active.includes(:integration, :user)
                   .where(workspace: workspace, user: user, account_type: "personal").to_a
    end

    # [{ platform:, url:, name:, account:, actions: [{ kind:, available:, reason: }], self_report: }]
    def call
      @post.targets.map { |target| for_target(target) }
    end

    def for_target(target)
      platform = target["platform"]
      account = account_for(platform)
      {
        platform: platform,
        url: target["url"],
        name: target["name"],
        account: account && { id: account.id, name: account.name, handle: account.handle },
        actions: KINDS.fetch(platform, []).map { |kind| { kind: kind, **availability(target, account, kind) } },
        self_report: true
      }
    end

    # nil, or the reason this kind cannot be sent for this member.
    def refusal(target, kind)
      return "#{name(target["platform"])} cannot do that through Olli." unless KINDS.fetch(target["platform"], []).include?(kind)

      availability(target, account_for(target["platform"]), kind)[:reason]
    end

    def account_for(platform)
      @accounts ||= self.class.accounts_for(@user, @workspace)
      @accounts.find { |account| account.platform == platform && account.connected? }
    end

    private

    def availability(target, account, kind)
      reason = blocker(target, account, kind)
      # fix_in_settings: connecting or reconnecting the account would allow it.
      { available: reason.nil?, reason: reason, fix_in_settings: !reason.nil? && (account.nil? || reason.start_with?("Reconnect")) }
    end

    def blocker(target, account, kind)
      platform = target["platform"]
      return "Connect your #{name(platform)} profile in Settings to do this from Olli." unless account
      return "This is your own post." if target["account_id"].present? && @accounts.any? { |a| a.id == target["account_id"] }
      return "Olli can only link to this #{name(platform)} post." if target["id"].blank?
      return "Your workspace's plan does not include X." if platform == "twitter" && !Social::XAccess.allowed?(@workspace)

      missing = required_scopes(platform, kind) - Array(account.integration.scopes)
      "Reconnect #{name(platform)} in Settings to allow this." if missing.any?
    end

    def required_scopes(platform, kind)
      case platform
      when "linkedin" then kind == "repost" ? %w[w_member_social] : %w[w_member_social_feed]
      when "twitter" then %w[tweet.write]
      when "threads" then %w[threads_content_publish]
      when "bluesky"
        case kind
        when "like" then [::Bluesky::OAuthService::LIKE_SCOPE]
        when "repost" then [::Bluesky::OAuthService::REPOST_SCOPE]
        else []
        end
      else []
      end
    end

    def name(platform)
      NETWORK_NAMES.fetch(platform, platform.to_s.capitalize)
    end
  end
end
