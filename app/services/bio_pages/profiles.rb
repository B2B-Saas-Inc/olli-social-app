# frozen_string_literal: true

module BioPages
  # The profiles a member can put on the page without typing an address: the
  # accounts this workspace publishes as. That is the member's own personal
  # accounts and the one company page the workspace chose for each network in
  # Settings, Integrations. A connection brings every page its owner manages,
  # often other brands', and those are never offered here. Each carries the link to the profile where
  # Olli can work it out, and none where it can't (a personal LinkedIn profile),
  # so the editor asks for that one.
  class Profiles
    # SocialAccount platform => the page's network.
    NETWORKS = { "linkedin" => "linkedin", "twitter" => "x", "facebook" => "facebook", "instagram" => "instagram",
                 "threads" => "threads", "bluesky" => "bluesky", "youtube" => "youtube" }.freeze

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def call
      SocialAccount.destinations_for(@user, @workspace).includes(:integration).order(:account_type, :created_at)
                   .select { |account| NETWORKS.key?(account.platform) && account.integration&.status_active? }
                   .map { |account| serialize(account) }
                   .uniq { |profile| [profile[:network], profile[:url] || profile[:id]] }
    end

    # The public address of an account, or nil.
    def self.url_for(account)
      handle = account.handle.to_s.strip.delete_prefix("@").presence
      case account.platform
      when "twitter" then handle && "https://x.com/#{handle}"
      when "instagram" then handle && "https://www.instagram.com/#{handle}"
      when "threads" then handle && "https://www.threads.net/@#{handle}"
      when "bluesky" then handle && "https://bsky.app/profile/#{handle}"
      when "facebook" then "https://www.facebook.com/#{account.external_id}"
      when "youtube" then handle ? "https://www.youtube.com/@#{handle}" : "https://www.youtube.com/channel/#{account.external_id}"
      when "linkedin" then linkedin_url(account, handle)
      end
    end

    def self.linkedin_url(account, handle)
      return unless account.account_type == "organization"

      "https://www.linkedin.com/company/#{handle || account.external_id}"
    end

    private

    def serialize(account)
      { id: account.id, network: NETWORKS.fetch(account.platform), platform: account.platform, name: account.name,
        handle: account.handle, account_type: account.account_type, avatar_url: account.avatar_url, url: self.class.url_for(account) }
    end
  end
end
