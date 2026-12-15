# frozen_string_literal: true

module BioPages
  # Where a click on a Link in bio link goes. The workspace's UTM settings are
  # applied now rather than when the link was made, because the source (which
  # social network sent the visitor to the page) is known only at click time.
  module Click
    FALLBACK = "bio"
    CONTENT = "link-in-bio"

    def self.target(bio, source)
      return bio.destination_url unless bio.destination_url.match?(%r{\Ahttps?://}i)

      source = source.presence || FALLBACK
      values = {
        "network" => source,
        "network_company" => Source.company(source),
        "account" => bio.handle,
        "post_id" => CONTENT, # so the default utm_content, {post_id}, reads link-in-bio
        "workspace" => bio.workspace_slug
      }
      ShortLinks::Utm.tag(bio.destination_url, bio.utm, values)
    end
  end
end
