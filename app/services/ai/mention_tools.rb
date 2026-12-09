# frozen_string_literal: true

module Ai
  # The avatar's @mention tools: the same directory and policy as MentionsController.
  class MentionTools
    # Added to the descriptions of the tools that write post text.
    TAG_RULE = "To tag a person or company, find them with search_mentions, save them with create_mention, " \
               "and put the token it returns, @[Name](mention:<id>), in the text. Each network gets its own " \
               "form of the tag."

    SEARCH_DESCRIPTION = "Find people and companies to tag in a post: workspace members' accounts, the " \
                         "workspace's company pages, tracked profiles and people tagged before. Set " \
                         "include_bluesky to also search Bluesky. X is never searched. Then call create_mention " \
                         "with the chosen key to get the token to put in the text."

    CREATE_DESCRIPTION = "Save a person or company to tag and return the token to put in a post, " \
                         "@[Name](mention:<id>). Pass key from search_mentions, or key \"linkedin\" with " \
                         "profile (a LinkedIn company URL, an urn:li:person/organization URN, or a /in/ profile " \
                         "URL of a tracked profile) and name. The result lists the networks the tag links on; " \
                         "elsewhere the plain name is sent."

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def search(input)
      refusal = refusal_unless(:index?)
      return refusal if refusal

      found = directory.suggestions(input[:query])
      found += directory.bluesky(input[:query]) if input[:include_bluesky] && input[:query].to_s.strip.length >= 2
      { suggestions: found.uniq { |entry| entry[:key] }.map { |entry| suggestion(entry) } }
    end

    def create(input)
      refusal = refusal_unless(:create?)
      return refusal if refusal

      profile = directory.pick!(key: input[:key], profile: input[:profile], name: input[:name])
      { success: true, mention: profile_json(profile) }
    rescue Mentions::Directory::Invalid, ActiveRecord::RecordNotFound => e
      { success: false, error: e.message }
    end

    private

    def directory
      @directory ||= Mentions::Directory.new(@workspace, @user)
    end

    def refusal_unless(action)
      return if MentionProfilePolicy.new(@user, MentionProfile.new(workspace: @workspace)).public_send(action)

      { success: false, error: "Only members of this workspace can tag people." }
    end

    def suggestion(entry)
      { key: entry[:key], name: entry[:name], kind: entry[:kind], source: entry[:source],
        saved_id: entry[:id], networks: networks(entry[:identities].to_h) }
    end

    def profile_json(profile)
      { id: profile.id, name: profile.name, kind: profile.kind, token: Mentions::Renderer.token(profile),
        networks: networks(profile.identities) }
    end

    # The networks a tag links on, from the identities it has.
    def networks(identities)
      identities = identities.symbolize_keys
      {
        "linkedin" => identities[:linkedin_urn], "twitter" => identities[:twitter_handle],
        "bluesky" => identities[:bluesky_did] || identities[:bluesky_handle], "threads" => identities[:threads_username],
        "instagram" => identities[:instagram_username]
      }.compact_blank.keys
    end
  end
end
