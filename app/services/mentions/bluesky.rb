# frozen_string_literal: true

module Mentions
  # Bluesky's public AppView: anyone can be found and tagged without signing in.
  module Bluesky
    APPVIEW = "https://public.api.bsky.app/xrpc"
    LIMIT = 6
    CACHE_FOR = 10.minutes

    # People whose handle or name starts like the query. Empty if Bluesky is
    # unreachable: suggestions from the workspace still work.
    def self.search(query)
      query = query.to_s.strip.delete_prefix("@")
      return [] if query.length < 2

      Rails.cache.fetch(["mentions/bluesky", query.downcase], expires_in: CACHE_FOR) do
        actors = Social::Http.get("#{APPVIEW}/app.bsky.actor.searchActorsTypeahead", q: query, limit: LIMIT)["actors"]
        Array(actors).filter_map { |actor| profile_from(actor) }
      end
    rescue Faraday::Error, JSON::ParserError => e
      Rails.logger.warn("[Mentions::Bluesky] search failed: #{e.class}")
      []
    end

    # Who a DID is now, as Bluesky says, so a tag never trusts the browser's
    # word for which handle goes with which account.
    def self.profile(did)
      return unless did.to_s.match?(MentionProfile::BLUESKY_DID)

      profile_from(Social::Http.get("#{APPVIEW}/app.bsky.actor.getProfile", actor: did))
    rescue Faraday::Error, JSON::ParserError
      nil
    end

    def self.profile_from(actor)
      did = actor["did"].to_s
      handle = actor["handle"].to_s.downcase
      return unless did.match?(MentionProfile::BLUESKY_DID) && handle.match?(MentionProfile::BLUESKY_HANDLE)
      return if handle == "handle.invalid"

      { did: did, handle: handle, name: actor["displayName"].to_s.squish.presence || handle,
        avatar_url: actor["avatar"] }
    end
  end
end
