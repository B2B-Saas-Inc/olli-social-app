# frozen_string_literal: true

module Mentions
  # Reads the LinkedIn person or company someone pasted, as a URN or a profile
  # link, into the URN a LinkedIn tag needs.
  #
  # LinkedIn's API does not turn a member's /in/ link into their id for an app
  # like this one, so a person's link only works when the workspace already
  # tracks them with their URN. Company links work by number, by the
  # workspace's own pages, or by asking LinkedIn for the page's vanity name.
  class LinkedinTarget
    class Unresolved < StandardError; end

    URN = /\Aurn:li:(person|organization|company):([A-Za-z0-9_-]+)\z/
    HOSTS = /\A([a-z]{2,3}\.)?linkedin\.com\z/
    PERSON_HELP = "LinkedIn does not share a member's id from their profile link. Paste their URN " \
                  "(urn:li:person:...) instead, or track them as a profile with their URN."

    Result = Struct.new(:urn, :name, :kind)

    # A tracked profile's URN may have been saved bare or in full.
    def self.person_urn(value)
      value = value.to_s.strip
      return value if value.match?(/\Aurn:li:person:[A-Za-z0-9_-]+\z/)

      "urn:li:person:#{value}" if value.match?(/\A[A-Za-z0-9_-]+\z/)
    end

    def initialize(workspace, user)
      @workspace = workspace
      @user = user
    end

    def resolve(input)
      input = input.to_s.strip
      if (match = input.match(URN))
        kind = match[1] == "person" ? "person" : "organization"
        return Result.new("urn:li:#{kind}:#{match[2]}", nil, kind)
      end

      uri = parse_url(input)
      raise Unresolved, "Paste a LinkedIn profile or company link, or a URN such as urn:li:person:..." unless uri

      section, slug = uri.path.split("/").compact_blank
      slug = CGI.unescape(slug.to_s)
      case section
      when "in" then person(slug)
      when "company", "showcase", "school" then organization(slug)
      else raise Unresolved, "That LinkedIn link is not a person or a company page."
      end
    end

    private

    def parse_url(input)
      input = "https://#{input}" unless input.match?(%r{\Ahttps?://}i)
      uri = URI.parse(input)
      uri if uri.host.to_s.downcase.match?(HOSTS)
    rescue URI::InvalidURIError
      nil
    end

    def person(slug)
      raise Unresolved, PERSON_HELP if slug.blank?

      tracked = @workspace.tracked_profiles.where.not(linkedin_urn: [nil, ""])
                          .where("lower(linkedin_username) = :slug OR profile_url ILIKE :link",
                                 slug: slug.downcase, link: "%/in/#{ActiveRecord::Base.sanitize_sql_like(slug)}%")
                          .first
      urn = tracked && self.class.person_urn(tracked.linkedin_urn)
      raise Unresolved, PERSON_HELP unless urn

      Result.new(urn, tracked.display_name, "person")
    end

    def organization(slug)
      raise Unresolved, "That LinkedIn company link has no page name in it." if slug.blank?
      return Result.new("urn:li:organization:#{slug}", nil, "organization") if slug.match?(/\A\d+\z/)

      page = @workspace.social_accounts.where(platform: "linkedin", account_type: "organization")
                       .where("lower(handle) = ?", slug.downcase).first
      return Result.new("urn:li:organization:#{page.external_id}", page.name, "organization") if page

      lookup(slug) || raise(Unresolved, "LinkedIn did not find that company page. Paste its URN " \
                                        "(urn:li:organization:...) or a link with its number.")
    end

    # Asks LinkedIn with a connection in this workspace, the user's own first.
    def lookup(vanity)
      integrations = @workspace.integrations.where(platform: "linkedin").status_active
                               .order(Arel.sql(ActiveRecord::Base.sanitize_sql_array(["user_id = ? DESC", @user.id])))
      integrations.limit(3).each do |integration|
        data = ::Linkedin::ApiClient.new(integration).get("/rest/organizations", params: { q: "vanityName", vanityName: vanity })
        found = Array(data["elements"]).first
        return Result.new("urn:li:organization:#{found["id"]}", found["localizedName"], "organization") if found&.dig("id")
      rescue StandardError => e
        Rails.logger.info("[Mentions::LinkedinTarget] vanity lookup failed: #{e.class}")
      end
      nil
    end
  end
end
