# frozen_string_literal: true

module Mentions
  # Who can be tagged from the Compose screen, and saving the one picked.
  #
  # Suggestions come from what the workspace already knows: people tagged
  # before, members' connected profiles, the company's pages and tracked
  # profiles. Bluesky is searched separately (Mentions::Bluesky). X is never
  # searched, because every X API call is billed.
  class Directory
    class Invalid < StandardError; end

    LIMIT = 8
    IDENTITY_FIELDS = %i[linkedin_urn linkedin_name twitter_handle bluesky_handle bluesky_did threads_username
                         instagram_username].freeze

    def initialize(workspace, user)
      @workspace = workspace
      @user = user
    end

    # Suggestions whose name or handles start a word with the query. An empty
    # query lists the people tagged most recently.
    def suggestions(query)
      query = query.to_s.strip.delete_prefix("@").downcase
      stored = @workspace.mention_profiles.index_by(&:source_key)
      fresh = (members + companies + tracked(query)).select { |entry| matches?(entry, query) }
      fresh_keys = fresh.pluck(:key)

      saved = @workspace.mention_profiles.recent.limit(50).reject { |profile| fresh_keys.include?(profile.source_key) }
      recent = saved.map { |profile| from_profile(profile) }.select { |entry| matches?(entry, query) }
      used = fresh.select { |entry| stored[entry[:key]]&.last_used_at }
                  .sort_by { |entry| -stored[entry[:key]].last_used_at.to_f }
      rest = fresh - used

      (used.map { |entry| entry.merge(id: stored[entry[:key]].id) } + recent + rest.map { |entry| entry.merge(id: stored[entry[:key]]&.id) })
        .uniq { |entry| entry[:key] }.first(LIMIT)
    end

    def bluesky(query)
      Mentions::Bluesky.search(query).map { |actor| bluesky_entry(actor) }
    end

    # Saves the picked suggestion, refreshed from its source, and returns it.
    # params: key, plus profile and name for a LinkedIn person or company
    # pasted by hand.
    def pick!(params)
      key = params[:key].to_s
      attributes = case key
                   when /\Amention:(.+)\z/ then return touch!(@workspace.mention_profiles.find(Regexp.last_match(1)))
                   when /\Auser:(.+)\z/ then members.find { |entry| entry[:key] == key }
                   when /\Acompany:(.+)\z/ then companies.find { |entry| entry[:key] == key }
                   when /\Atracked_profile:(.+)\z/ then tracked_entry(@workspace.tracked_profiles.active_profiles.find(Regexp.last_match(1)))
                   when /\Abluesky:(.+)\z/ then bluesky_entry(bluesky_profile!(Regexp.last_match(1)))
                   when "linkedin" then linkedin_entry(params[:profile], params[:name])
                   end
      raise Invalid, "That suggestion is no longer available." unless attributes

      save!(attributes)
    end

    private

    def save!(entry)
      profile = @workspace.mention_profiles.find_or_initialize_by(source_key: entry[:key])
      # Every identity comes from the source again, so one disconnected since is dropped.
      identities = IDENTITY_FIELDS.index_with(nil).merge(entry[:identities])
      profile.assign_attributes(identities.merge(name: entry[:name], kind: entry[:kind], avatar_url: entry[:avatar_url]))
      profile.created_by ||= @user
      touch!(profile)
    rescue ActiveRecord::RecordInvalid => e
      raise Invalid, e.record.errors.full_messages.to_sentence
    end

    def touch!(profile)
      profile.last_used_at = Time.current
      profile.save!
      profile
    end

    def matches?(entry, query)
      return true if query.empty?

      words = [entry[:name], *entry[:identities].values_at(:twitter_handle, :bluesky_handle, :threads_username, :instagram_username)]
      words.compact.any? { |word| word.downcase.split(/[\s._-]+/).push(word.downcase).any? { |part| part.start_with?(query) } }
    end

    # One entry per member, with every personal profile they connected here.
    def members
      @members ||= begin
        active = @workspace.workspace_memberships.active_members.select(:user_id)
        @workspace.social_accounts.status_active.where(account_type: "personal", user_id: active)
                  .includes(:user).group_by(&:user).map do |user, accounts|
          linkedin = accounts.find { |account| account.platform == "linkedin" }
          entry("user:#{user.id}", linkedin&.name.presence || user.full_name, "person", accounts)
        end
      end
    end

    # One entry per company, joining its pages on each network by name.
    def companies
      @companies ||= @workspace.social_accounts.status_active.where(account_type: "organization")
                               .group_by { |account| account.name.to_s.squish.downcase }.map do |name, accounts|
        entry("company:#{name}", accounts.first.name, "organization", accounts)
      end
    end

    def entry(key, name, kind, accounts)
      identities = {}
      avatar = nil
      accounts.sort_by { |account| account.platform == "linkedin" ? 0 : 1 }.each do |account|
        avatar ||= account.avatar_url
        identities.merge!(identities_of(account)) { |_, old, _| old }
      end
      { key: key, name: name, kind: kind, avatar_url: avatar, source: key.split(":").first, identities: identities }
    end

    def identities_of(account)
      handle = account.handle.to_s.delete_prefix("@").presence
      case account.platform
      when "linkedin"
        kind = account.account_type == "organization" ? "organization" : "person"
        { linkedin_urn: "urn:li:#{kind}:#{account.external_id}", linkedin_name: account.name }
      when "twitter" then { twitter_handle: handle }
      when "threads" then { threads_username: handle }
      when "instagram" then { instagram_username: handle }
      when "bluesky" then handle ? { bluesky_handle: handle, bluesky_did: account.external_id } : {}
      else {}
      end.compact
    end

    def tracked(query)
      scope = @workspace.tracked_profiles.active_profiles.order(:display_name).limit(20)
      scope = scope.where("display_name ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(query)}%") if query.present?
      scope.map { |profile| tracked_entry(profile) }
    end

    def tracked_entry(profile)
      urn = LinkedinTarget.person_urn(profile.linkedin_urn)
      { key: "tracked_profile:#{profile.id}", name: profile.display_name, kind: "person", avatar_url: profile.photo_url,
        source: "tracked_profile", identities: urn ? { linkedin_urn: urn, linkedin_name: profile.display_name } : {} }
    end

    def bluesky_profile!(did)
      Mentions::Bluesky.profile(did) || raise(Invalid, "Bluesky did not find that account.")
    end

    def bluesky_entry(actor)
      { key: "bluesky:#{actor[:did]}", name: actor[:name], kind: "person", avatar_url: actor[:avatar_url], source: "bluesky",
        identities: { bluesky_handle: actor[:handle], bluesky_did: actor[:did] } }
    end

    def linkedin_entry(input, name)
      target = LinkedinTarget.new(@workspace, @user).resolve(input)
      name = name.to_s.squish.presence || target.name
      raise Invalid, "Enter the name as it appears on LinkedIn." if name.blank?

      { key: "linkedin:#{target.urn}", name: name, kind: target.kind, avatar_url: nil, source: "linkedin",
        identities: { linkedin_urn: target.urn, linkedin_name: name } }
    rescue LinkedinTarget::Unresolved => e
      raise Invalid, e.message
    end

    def from_profile(profile)
      { key: profile.source_key, id: profile.id, name: profile.name, kind: profile.kind, avatar_url: profile.avatar_url,
        source: "mention", identities: profile.identities.compact }
    end
  end
end
