# frozen_string_literal: true

module Studio
  # Starts a template without a screenshot: designed from a description, as a
  # blank canvas to build on, or from a Figma frame. The Studio endpoints and
  # the avatar's tools both start templates here, so they refuse alike.
  class TemplateStart
    # A request that cannot be started, with a message for the person.
    class Refused < StandardError
      attr_reader :code

      def initialize(message, code:)
        super(message)
        @code = code
      end
    end

    SIZES = TemplateSchema::Sizes::SIZE_SHAPES
    MAX_PROMPT = StudioTemplate::MAX_PROMPT
    # A Figma import takes the frame's name unless the person gave one.
    FIGMA_NAME = "Figma design"

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # Olli designs it in the background: one AI request.
    def from_prompt(prompt:, name: nil, size: nil)
      prompt = prompt.to_s.strip
      refuse "Describe the design you want.", "PROMPT_REQUIRED" if prompt.blank?
      refuse "Keep the description under #{MAX_PROMPT} characters.", "PROMPT_TOO_LONG" if prompt.length > MAX_PROMPT

      size = size_key(size)
      ::Ai::BaseService.new.check_quota!(workspace: @workspace)
      queue(origin: "prompt", prompt: prompt, name: named(name, prompt.truncate(60, omission: "…")),
            source_ref: { "size" => size })
    end

    # A ready template with one headline to start from. No AI request.
    def blank(name: nil, size: nil)
      width, height = SIZES.fetch(size_key(size))
      @workspace.studio_templates.create!(
        created_by: @user, origin: "blank", status: "ready", name: named(name, "Untitled design"),
        definition: TemplateSchema.normalize(blank_definition(width, height))
      ).tap { |template| TemplateBuild.add_thumbnail(template) }
    end

    # The frame is read in the background with the person's own Figma sign-in.
    def from_figma(url:, name: nil)
      refuse "Figma imports are not set up on this server yet.", "FIGMA_NOT_CONFIGURED" unless ::Figma::OAuthService.configured?

      link = ::Figma::Link.parse(url)
      refuse ::Figma::Link::HELP, "INVALID_FIGMA_LINK" unless link
      refuse "Connect your Figma account first.", "FIGMA_NOT_CONNECTED" unless connected_to_figma?

      queue(origin: "figma", name: named(name, FIGMA_NAME),
            source_ref: { "file_key" => link.file_key, "node_id" => link.node_id, "url" => link.url })
    end

    private

    def queue(**attributes)
      template = @workspace.studio_templates.create!(created_by: @user, status: "extracting", **attributes)
      TemplateBuild.start(template, @user)
      template
    end

    def connected_to_figma?
      @workspace.figma_connections.exists?(user_id: @user.id)
    end

    def size_key(raw)
      key = raw.to_s.strip.presence || "1:1"
      refuse "Choose one of these sizes: #{SIZES.keys.to_sentence}.", "INVALID_SIZE" unless SIZES.key?(key)
      key
    end

    def named(name, fallback)
      name.to_s.strip.presence&.slice(0, 120) || fallback
    end

    def refuse(message, code)
      raise Refused.new(message, code: code)
    end

    def blank_definition(width, height)
      margin = (width * 0.07).round
      size = (width * 0.085).round
      {
        "canvas" => { "width" => width, "height" => height, "background" => { "type" => "solid", "color" => "palette.background" } },
        "layers" => [{
          "id" => "headline", "name" => "Headline", "type" => "text", "field" => "headline", "text" => "Your headline",
          "x" => margin, "y" => margin, "width" => width - (margin * 2), "height" => (size * 1.15 * 3).round,
          "style" => { "font" => "heading", "size" => size, "weight" => 700, "color" => "palette.text",
                       "align" => "left", "vertical_align" => "top", "line_height" => 1.15, "max_lines" => 3 }
        }],
        "fields" => [{ "key" => "headline", "label" => "Headline", "kind" => "text", "max_chars" => 80 }]
      }
    end
  end
end
