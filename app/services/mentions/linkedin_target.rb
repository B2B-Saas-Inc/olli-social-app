# frozen_string_literal: true

module Mentions
  # Reads the LinkedIn person or company someone pasted, as a URN or a profile
  # link, into the URN a LinkedIn tag needs.
  #
  # A person's /in/ link or bare handle works when the workspace tracks them
  # with their URN, or when they follow a LinkedIn page the workspace posts as:
  # LinkedIn only looks up members by profile link among a page's followers.
  # Company links work by number, by the workspace's own pages, or by asking
  # LinkedIn for the page's vanity name.
  class LinkedinTarget
    class Unresolved < StandardError; end

    URN = /\Aurn:li:(person|organization|company):([A-Za-z0-9_-]+)\z/
    HOSTS = /\A([a-z]{2,3}\.)?linkedin\.com\z/
    HANDLE = /\A@?([\p{L}\p{N}_-]{3,100})\z/
    PERSON_HELP = "LinkedIn only finds a person from their profile link if they follow one of this workspace's " \
                  "LinkedIn pages. Paste their URN (urn:li:person:...) instead, or track them as a profile with their URN."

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

      return person(input.match(HANDLE)[1]) if input.match?(HANDLE)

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
      raise Unresolved, PERSON_HELP unless slug.match?(/\A[\p{L}\p{N}_-]{1,150}\z/)

      tracked_person(slug) || follower(slug) || raise(Unresolved, PERSON_HELP)
    end

    def tracked_person(slug)
      # Only validated slug characters reach this anchored PostgreSQL pattern.
      link = "^(https?://)?([a-z]{2,3}\\.)?linkedin\\.com/in/#{slug}/?([?#].*)?$"
      matches = @workspace.tracked_profiles.active_profiles.where.not(linkedin_urn: [nil, ""])
                          .where("lower(linkedin_username) = :slug OR profile_url ~* :link",
                                 slug: slug.downcase, link: link).limit(2).to_a
      raise Unresolved, PERSON_HELP if matches.size > 1

      tracked = matches.first
      return unless tracked
      raise Unresolved, PERSON_HELP if tracked.linkedin_username.present? && !tracked.linkedin_username.casecmp?(slug)
      raise Unresolved, PERSON_HELP if tracked.profile_url.present? && !Regexp.new(link, Regexp::IGNORECASE).match?(tracked.profile_url)

      urn = self.class.person_urn(tracked.linkedin_urn)
      Result.new(urn, tracked.display_name, "person") if urn
    end

    # Asks LinkedIn, as each page the workspace posts as, for the follower
    # with this profile link.
    def follower(slug)
      link = "https://www.linkedin.com/in/#{slug}"
      @workspace.social_accounts.where(platform: "linkedin", account_type: "organization").includes(:integration)
                .select { |page| page.integration&.status_active? }.first(3).each do |page|
        data = ::Linkedin::ApiClient.new(page.integration).get(
          "/rest/vanityUrl", params: { q: "vanityUrlAsOrganization", vanityUrl: link,
                                       organization: "urn:li:organization:#{page.external_id}" }
        )
        elements = Array(data["elements"])
        next unless elements.one?

        urn = self.class.person_urn(elements.first&.dig("member"))
        return Result.new(urn, nil, "person") if urn
      rescue StandardError => e
        Rails.logger.info("[Mentions::LinkedinTarget] follower lookup failed: #{e.class}")
      end
      nil
    end

    def organization(slug)
      raise Unresolved, "That LinkedIn company link has no page name in it." if slug.blank?
      return Result.new("urn:li:organization:#{slug}", nil, "organization") if slug.match?(/\A\d+\z/)

      pages = @workspace.social_accounts.where(platform: "linkedin", account_type: "organization")
                        .where("lower(handle) = ?", slug.downcase).limit(2).to_a
      raise Unresolved, "More than one LinkedIn page matches." if pages.length > 1

      page = pages.first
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
        matches = Array(data["elements"])
        next unless matches.one?

        found = matches.first
        next if found["vanityName"].present? && !found["vanityName"].casecmp?(vanity)
        return Result.new("urn:li:organization:#{found["id"]}", found["localizedName"], "organization") if found&.dig("id")
      rescue StandardError => e
        Rails.logger.info("[Mentions::LinkedinTarget] vanity lookup failed: #{e.class}")
      end
      nil
    end
  end
end
