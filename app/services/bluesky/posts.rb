# frozen_string_literal: true

module Bluesky
  # Reads public posts from Bluesky's AppView: what a like, repost or reply
  # needs to point at, and the at:// address behind a bsky.app link.
  module Posts
    APPVIEW = "https://public.api.bsky.app/xrpc"
    AT_URI = %r{\Aat://(did:plc:[a-z2-7]{24})/app\.bsky\.feed\.post/([a-z2-7]{13})\z}
    WEB_URL = %r{\Ahttps://bsky\.app/profile/([A-Za-z0-9.:-]+)/post/([a-z2-7]{13})(?:[/?#]|\z)}

    # => { uri:, cid:, root: { uri:, cid: } }. The root is the thread's first post.
    def self.find(uri)
      raise Social::PublishError, "Not a Bluesky post" unless AT_URI.match?(uri.to_s)

      post = Array(Social::Http.get("#{APPVIEW}/app.bsky.feed.getPosts", uris: uri)["posts"]).find { |p| p["uri"] == uri }
      raise Social::PublishError, "Bluesky could not find this post" unless post && post["cid"].present?

      own = { uri: post["uri"], cid: post["cid"] }
      root = post.dig("record", "reply", "root")
      own.merge(root: root ? { uri: root["uri"], cid: root["cid"] } : own)
    end

    # The at:// address of a bsky.app link, or nil.
    def self.uri_for(url)
      actor, rkey = WEB_URL.match(url.to_s)&.captures
      return unless actor

      did = actor.start_with?("did:") ? actor : Social::Http.get("#{APPVIEW}/com.atproto.identity.resolveHandle", handle: actor)["did"]
      uri = "at://#{did}/app.bsky.feed.post/#{rkey}"
      uri if AT_URI.match?(uri)
    end
  end
end
