# frozen_string_literal: true

module Ai
  # Studio's third AI call: designing a template from a description. The model
  # lays the design out in canvas pixels with Studio's own layer kinds, and
  # Studio::TemplateSchema cleans what it returns, as it does for a screenshot.
  # One AI request against the plan's monthly allowance.
  class StudioDesignService < StudioTemplateService
    FEATURE = "studio_design"
    DESIGN_SYSTEM_PROMPT = "You are a graphic designer who lays out social media posts as editable templates. " \
                           "Reply with JSON only."
    MAX_PROMPT = StudioTemplate::MAX_PROMPT
    MAX_POST = 1500
    # The reply's shape, shown to the model.
    EXAMPLE = <<~JSON
      {
        "canvas": { "background": { "type": "solid", "color": "palette.background" } },
        "palette": { "primary": "#1D4ED8", "secondary": "#0F172A", "accent": "#FACC15", "text": "#0F172A", "background": "#F8FAFC" },
        "fonts": { "heading": "Space Grotesk", "body": "Inter" },
        "caption": { "text": "" },
        "layers": [
          { "id": "bar", "name": "Accent bar", "type": "shape", "shape": "rect", "x": 76, "y": 76, "width": 120, "height": 14, "radius": 7, "fill": "palette.accent" },
          { "id": "headline", "name": "Headline", "type": "text", "x": 76, "y": 130, "width": 928, "height": 330, "text": "Your headline here", "field": "headline",
            "style": { "font": "heading", "size": 96, "weight": 700, "color": "palette.text", "align": "left", "vertical_align": "top", "line_height": 1.1, "max_lines": 3 } },
          { "id": "body", "name": "Supporting line", "type": "text", "x": 76, "y": 500, "width": 800, "height": 140, "text": "One line that says why it matters.", "field": "body",
            "style": { "font": "body", "size": 40, "weight": 400, "color": "palette.text", "align": "left", "vertical_align": "top", "line_height": 1.3, "max_lines": 2 } },
          { "id": "logo", "name": "Logo", "type": "image", "x": 76, "y": 900, "width": 220, "height": 104, "fit": "contain", "brand": "logo" }
        ],
        "fields": [
          { "key": "headline", "label": "Headline", "kind": "text", "max_chars": 60, "hint": "The one thing to remember" },
          { "key": "body", "label": "Supporting line", "kind": "text", "max_chars": 110 }
        ]
      }
    JSON

    # +size+ is a Studio::TemplateSchema::Sizes::SIZE_SHAPES key. +post+ is the
    # text of a post the design goes with: the design is then finished as it
    # comes (its wording final, no empty picture slots), not a template to fill.
    # Returns { definition:, model: } or raises TemplateSchema::Invalid.
    def design(workspace:, user:, prompt:, size: "1:1", post: nil)
      check_quota!(workspace: workspace)
      Ai::Observability.start_trace(user: user, workspace: workspace, feature: FEATURE)

      width, height = self.class.canvas(size)
      text = design_prompt(workspace, prompt.to_s.strip.slice(0, MAX_PROMPT), width, height, post)
      result = with_fallback do |service|
        service.generate_text(prompt: text, system_prompt: DESIGN_SYSTEM_PROMPT, max_tokens: 6000, temperature: 0.7)
      end
      record_usage(user, workspace, FEATURE, result, text)

      raw = parse_json(result[:content])
      raise Studio::TemplateSchema::Invalid, "The AI reply could not be read." unless raw.is_a?(Hash)

      raw["canvas"] = (raw["canvas"].is_a?(Hash) ? raw["canvas"] : {}).merge("width" => width, "height" => height)
      raw["layers"] = finished_layers(raw["layers"]) if post
      { definition: Studio::TemplateSchema.normalize(raw), model: served_model }
    end

    # [width, height] for a standard shape; a square for anything else.
    def self.canvas(size)
      Studio::TemplateSchema::Sizes::SIZE_SHAPES.fetch(size.to_s) { Studio::TemplateSchema::Sizes::SIZE_SHAPES["1:1"] }
    end

    private

    # A one-off for a post has no empty photo slots and takes nothing from a feed.
    def finished_layers(layers)
      kept = Array(layers).grep(Hash).reject { |layer| layer["type"] == "image" && layer["brand"] != "logo" }
      kept.map { |layer| layer.except("bind", "if_empty") }
    end

    def design_prompt(workspace, prompt, width, height, post)
      <<~PROMPT
        Design a social media graphic, #{width} × #{height} pixels, for #{workspace.name}.
        #{"About the company: #{workspace.description.to_s.squish.slice(0, 600)}" if workspace.description.present?}
        #{brand_lines(workspace)}

        #{post ? one_off_brief(prompt, post) : template_brief(prompt)}

        Build it from these layers only, listed bottom to top. x, y, width, height and sizes are canvas pixels.
        - "shape": panels, bars, cards, circles ("ellipse") and dividers ("line"), with "fill" and optional "radius" and "stroke". Do not draw the full background as a shape: put it in canvas.background, a solid colour or a gradient of two or three colours with an angle.
        - "text": one block of text each, with its wording in "text". style.font is "heading" or "body"; style.size is the line's letter height in pixels; style.max_lines says how many lines it may wrap to.
        - "image": a slot for a photo or the logo. #{image_rule(post)}

        Rules for a design that reads well:
        - Keep everything inside a margin of #{(width * 0.07).round} pixels from each edge, and line layers up on shared edges.
        - One clear headline of #{(width * 0.06).round} to #{(width * 0.11).round} pixels; supporting text no smaller than #{(width * 0.03).round} pixels. At most three text sizes.
        - Give each text layer a box wide enough for its words and tall enough for max_lines lines at size × line_height. Text layers must not overlap each other.
        - Text needs strong contrast with what is behind it.
        - Use at most 12 layers. Give each layer a short "name" a person would recognise, such as "Headline" or "Accent bar".
        - palette: five hex colours (primary, secondary, accent, text, background). Colour layers with tokens such as "palette.primary", so the design restyles when the palette changes. "palette.text" must read on "palette.background".
        - fonts: a heading and a body font from this list only: #{Studio::TemplateSchema::FONTS.join(", ")}.
        #{field_rule(post)}

        Reply with JSON shaped like this (the numbers are an example for a 1080 × 1080 canvas, not a layout to copy):
        #{EXAMPLE}
      PROMPT
    end

    def template_brief(prompt)
      <<~TEXT.strip
        The request: #{prompt}

        This is a reusable template: someone will change its words and pictures for each new post. Write sample wording that fits the request, real enough to judge the design by. Do not invent statistics, prices, dates or quotes; use plain placeholders such as "Your headline here" where the request gives no wording.
      TEXT
    end

    def one_off_brief(prompt, post)
      <<~TEXT.strip
        The graphic goes out with this post, so it must be finished as it is:
        """
        #{post.to_s.strip.slice(0, MAX_POST)}
        """
        #{"What the post is for: #{prompt}" if prompt.present?}

        Put the post's main point on the graphic in a few words (a headline of at most 60 characters, and at most one short supporting line). Use only facts and wording the post supports: no invented statistics, prices, dates or quotes. Do not repeat the whole post.
      TEXT
    end

    def image_rule(post)
      if post
        "Use no photo slots: the design must be complete with shapes and text. The only image allowed is the logo: " \
          '{ "type": "image", "brand": "logo", "fit": "contain" }.'
      else
        'Use one only where a photo belongs, with "placeholder" saying what goes there, and "brand": "logo" ' \
          '(with "fit": "contain") for the company logo. ' \
          "The design must still look finished while a photo slot is empty."
      end
    end

    def field_rule(post)
      if post
        '- Give the headline and any supporting line a "field" (a short snake_case name), so a person can still edit the words.'
      else
        '- Give a "field" (a short snake_case name) to each layer someone would change for a new post: headline, ' \
          "body text, names, dates, calls to action, photos. " \
          'List them in "fields" with a label, a kind ("text", "long_text" or "image"), max_chars for text and a ' \
          "short hint. Leave decoration without a field.\n#{feed_rule}"
      end
    end

    # Lets a template the request means for articles come ready to fill from an
    # RSS item (docs/studio-feed-fields.md).
    def feed_rule
      tokens = (Studio::TemplateSchema::FEED_TOKENS - ["image"]).map { |token| "{{#{token}}}" }.join(", ")
      "- Only when the request is for posts made from articles, blog posts, news or an RSS feed: also give each " \
        'layer the article fills a "bind" that says what goes in it. A text layer takes ' \
        "#{tokens}, alone or inside words, such as \"By {{author}} · {{published_at}}\". " \
        'The article\'s photo slot takes "{{image}}". Keep readable sample wording in "text", and add ' \
        '"if_empty": "hide" to a bound layer the design reads well without. Bind nothing in any other template.'
    end

    # The workspace's own colours and fonts, when it has set them.
    def brand_lines(workspace)
      kit = BrandKit.new(workspace).to_h
      return "" unless kit["configured"]

      colours = kit["palette"].map { |key, value| "#{key} #{value}" }.join(", ")
      "Use the company's brand colours as the palette: #{colours}."
    end
  end
end
