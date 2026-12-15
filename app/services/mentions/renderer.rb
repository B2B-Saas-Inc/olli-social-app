# frozen_string_literal: true

module Mentions
  # Turns the mention tokens in a post, "@[Name](mention:<id>)", into what each
  # network understands. Someone with no identity on a network is written as
  # their plain name there, so that nobody else is tagged by mistake.
  class Renderer
    TOKEN = /@\[((?:\\.|[^\\\]\n])*)\]\(mention:([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\)/
    # Networks where "@handle" in the text is the tag.
    HANDLE_FIELDS = { "twitter" => :twitter_handle, "threads" => :threads_username, "instagram" => :instagram_username }.freeze

    Mention = Struct.new(:name, :profile)

    # Text with every token written as the name it shows, for previews.
    def self.display(text)
      text.to_s.gsub(TOKEN) { unescape(Regexp.last_match(1)) }
    end

    def self.ids(text)
      text.to_s.scan(TOKEN).map { |_, id| id.downcase }.uniq
    end

    # The stored token for a profile, as src/lib/mentions.ts mentionToken writes it.
    def self.token(profile)
      name = profile.name.to_s.gsub(/[\\\]\n]/) { |char| char == "\n" ? " " : "\\#{char}" }
      "@[#{name}](mention:#{profile.id})"
    end

    def self.unescape(name)
      name.gsub(/\\(.)/, '\1')
    end

    # The text a network receives, for length checks and plain-text networks.
    def self.text(workspace, text, platform)
      new(workspace, text).text(platform)
    end

    def initialize(workspace, text, profiles: nil)
      @text = text.to_s
      ids = self.class.ids(@text)
      @profiles = profiles || (ids.any? && workspace ? workspace.mention_profiles.where(id: ids).index_by(&:id) : {})
    end

    def text(platform)
      segments.map { |part| part.is_a?(Mention) ? written(part, platform) : part }.join
    end

    # LinkedIn's commentary in its "little text" format: the text escaped, and
    # each tag as @[Name](urn), which must stay unescaped to work.
    def linkedin_commentary
      segments.map do |part|
        next ::Linkedin::PostService.escape_commentary(part) unless part.is_a?(Mention)

        profile = part.profile
        name = written(part, "linkedin")
        next ::Linkedin::PostService.escape_commentary(name) unless profile&.identity_on?("linkedin")

        "@[#{::Linkedin::PostService.escape_commentary(name)}](#{profile.linkedin_urn})"
      end.join
    end

    # Bluesky's text, and a mention facet for each tag over the bytes of its
    # "@handle", as Bluesky counts them.
    def bluesky
      text = +""
      facets = []
      segments.each do |part|
        written = part.is_a?(Mention) ? written(part, "bluesky") : part
        if part.is_a?(Mention) && part.profile&.identity_on?("bluesky")
          facets << { index: { byteStart: text.bytesize, byteEnd: text.bytesize + written.bytesize },
                      features: [{ "$type" => "app.bsky.richtext.facet#mention", did: part.profile.bluesky_did }] }
        end
        text << written
      end
      { text: text, facets: facets }
    end

    # Names in the post that the network will show untagged.
    def untagged(platform)
      segments.grep(Mention).reject { |part| part.profile&.identity_on?(platform) }.map { |part| name_of(part) }.uniq
    end

    def profiles
      @profiles.values
    end

    private

    def segments
      @segments ||= begin
        parts = []
        last = 0
        @text.to_enum(:scan, TOKEN).each do
          match = Regexp.last_match
          parts << @text[last...match.begin(0)] if match.begin(0) > last
          parts << Mention.new(self.class.unescape(match[1]), @profiles[match[2].downcase])
          last = match.end(0)
        end
        parts << @text[last..] if last < @text.length
        parts
      end
    end

    def written(part, platform)
      profile = part.profile
      return name_of(part) unless profile&.identity_on?(platform)

      case platform
      when "linkedin" then profile.linkedin_display_name
      when "bluesky" then "@#{profile.bluesky_handle}"
      else "@#{profile[HANDLE_FIELDS.fetch(platform)]}"
      end
    end

    def name_of(part)
      part.profile&.name.presence || part.name
    end
  end
end
