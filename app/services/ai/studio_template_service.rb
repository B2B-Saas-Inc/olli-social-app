# frozen_string_literal: true

module Ai
  # Studio's two AI calls: reading a screenshot of a post into a template, and
  # writing new copy for a template's text fields. Each is one AI request
  # against the plan's monthly allowance.
  class StudioTemplateService < BaseService
    # Providers that read images. OpenAI is not wired for it here.
    VISION_PROVIDERS = %i[gemini anthropic].freeze
    GRID = 1000.0
    # A creative this close to a standard social size is drawn at that size.
    SNAP_TOLERANCE = 0.08

    SYSTEM_PROMPT = "You turn images of social media posts into editable design templates. Reply with JSON only."

    def initialize
      super(config_prefix: "studio")
    end

    # Reads +template.source_image+ and returns
    # { definition:, source_box:, model: } or raises TemplateSchema::Invalid.
    def extract(template:, user:)
      workspace = template.workspace
      check_quota!(workspace: workspace)
      Ai::Observability.start_trace(user: user, workspace: workspace, feature: "studio_extract")

      image = Ai::ImageInput.prepare(template.source_image.blob)
      prompt = extraction_prompt
      result = with_vision_provider do |service|
        service.generate_text_with_image(prompt: prompt, image: image.data, media_type: image.media_type,
                                         system_prompt: SYSTEM_PROMPT, max_tokens: 8192, temperature: 0.2)
      end
      record_usage(user, workspace, "studio_extract", result, prompt)

      raw = parse_json(result[:content])
      box = creative_box(raw["creative_box"])
      definition = Studio::TemplateSchema.normalize(to_canvas(raw, box, image.width, image.height))
      { definition: definition, source_box: box.map { |v| (v / GRID).round(4) }, model: served_model }
    end

    # Returns { "field_key" => "text", ... } for the template's text fields.
    def suggest_copy(template:, topic:, user:)
      workspace = template.workspace
      check_quota!(workspace: workspace)
      Ai::Observability.start_trace(user: user, workspace: workspace, feature: "studio_copy")

      fields = template.fields.reject { |f| f["kind"] == "image" }
      raise Studio::TemplateSchema::Invalid, "This template has no text to write." if fields.empty?

      prompt = copy_prompt(template, fields, topic, workspace, user)
      result = with_fallback do |service|
        service.generate_text(prompt: prompt, system_prompt: "You write copy for social media graphics. Reply with JSON only.",
                              max_tokens: 2048, temperature: 0.8)
      end
      record_usage(user, workspace, "studio_copy", result, prompt)

      raw = parse_json(result[:content])
      raw = {} unless raw.is_a?(Hash)
      fields.each_with_object({}) do |field, copy|
        text = raw[field["key"]]
        copy[field["key"]] = text.to_s.strip.slice(0, field["max_chars"] || Studio::TemplateSchema::MAX_TEXT) if text.is_a?(String)
      end
    end

    private

    # The configured provider when it reads images, then one other that does.
    def with_vision_provider(&block)
      first, second = ([provider, fallback_provider] + VISION_PROVIDERS).uniq & VISION_PROVIDERS
      begin
        block.call(service_for(first))
      rescue ProviderError, RateLimitError, Faraday::Error => e
        Rails.logger.warn("[AI] Studio vision provider #{first} failed: #{e.class}. Trying #{second}.")
        raise e unless second

        block.call(service_for(second))
      end
    end

    def record_usage(user, workspace, feature, result, prompt)
      log_usage(user: user, workspace: workspace, feature: feature,
                input_tokens: result[:input_tokens] || estimate_tokens(prompt),
                output_tokens: result[:output_tokens] || estimate_tokens(result[:content]))
    end

    def served_model
      Ai::Observability.current&.served&.dig(:model) || config[:model]
    end

    def parse_json(text)
      cleaned = text.to_s.gsub(/```(?:json)?\s*/m, "").gsub(/```\s*/m, "").strip
      match = cleaned.start_with?("{", "[") ? cleaned : cleaned[/\{[\s\S]*\}/]
      raise Studio::TemplateSchema::Invalid, "The AI reply could not be read." if match.blank?

      JSON.parse(match)
    rescue JSON::ParserError
      raise Studio::TemplateSchema::Invalid, "The AI reply could not be read."
    end

    # [x0, y0, x1, y1] on the 0-1000 grid, the whole image when missing or too small.
    def creative_box(raw)
      values = Array(raw).first(4).map { |v| Float(v, exception: false) }
      return [0.0, 0.0, GRID, GRID] unless values.size == 4 && values.all?

      x0, y0, x1, y1 = values.map { |v| v.clamp(0.0, GRID) }
      x0, x1 = [x0, x1].minmax
      y0, y1 = [y0, y1].minmax
      return [0.0, 0.0, GRID, GRID] if x1 - x0 < 50 || y1 - y0 < 50

      [x0, y0, x1, y1]
    end

    # Turns grid units over the creative box into canvas pixels.
    def to_canvas(raw, box, image_width, image_height)
      creative_width = (box[2] - box[0]) / GRID * image_width
      creative_height = (box[3] - box[1]) / GRID * image_height
      width, height = canvas_size(creative_width, creative_height)
      sx = width / GRID
      sy = height / GRID

      layers = Array(raw["layers"]).grep(Hash).map { |layer| scale_layer(layer, sx, sy) }
      raw.merge("canvas" => (raw["canvas"].is_a?(Hash) ? raw["canvas"] : {}).merge("width" => width, "height" => height),
                "layers" => layers)
    end

    def canvas_size(creative_width, creative_height)
      ratio = creative_width / [creative_height, 1.0].max
      standard = Studio::TemplateSchema.canvas_size_for(creative_width, creative_height)
      return standard if (Math.log(standard[0].to_f / standard[1]) - Math.log(ratio)).abs <= SNAP_TOLERANCE

      min = Studio::TemplateSchema::MIN_CANVAS
      max = Studio::TemplateSchema::MAX_CANVAS
      height = (1080 / ratio).round
      return [1080, height.clamp(min, max)] if height <= max

      [(max * ratio).round.clamp(min, max), max]
    end

    def scale_layer(layer, x_scale, y_scale)
      scaled = layer.merge(
        "x" => scale(layer["x"], x_scale), "y" => scale(layer["y"], y_scale),
        "width" => scale(layer["width"], x_scale), "height" => scale(layer["height"], y_scale),
        "radius" => scale(layer["radius"], x_scale)
      )
      if layer["style"].is_a?(Hash)
        scaled["style"] = layer["style"].merge("size" => scale(layer["style"]["size"], y_scale),
                                               "min_size" => scale(layer["style"]["min_size"], y_scale))
      end
      scaled["stroke"] = layer["stroke"].merge("width" => scale(layer["stroke"]["width"], x_scale)) if layer["stroke"].is_a?(Hash)
      scaled.compact
    end

    def scale(value, factor)
      number = Float(value, exception: false)
      number && (number * factor).round(1)
    end

    def extraction_prompt
      fonts = Studio::TemplateSchema::FONTS.join(", ")
      <<~PROMPT
        Read this screenshot of a social media post and describe its graphic as a reusable template.

        1. Find the creative. If the post has an attached image or graphic, the creative is that graphic alone: leave out the app around it (profile picture, name, handle, timestamp, buttons, counts). If the post is text only, such as a tweet, the creative is the post card itself, and its name, handle and text become layers. Give creative_box as [x0, y0, x1, y1] on a 0-1000 grid over the whole screenshot.
        2. Put the post's own text that sits outside the creative (its caption) in caption.text. Use "" when there is none.
        3. Describe the creative as layers, listed bottom to top. Every position and size is on a 0-1000 grid over the creative box: x and width across it, y, height and style.size down it.
           - "text": each separate block of text, with its exact wording in "text". style.size is the cap-to-descender height of one line on the grid.
           - "image": photos, illustrations, logos, avatars, product shots. Do not rebuild them from shapes. Add "placeholder" saying what belongs there, and "brand": "logo" for the brand's logo.
           - "shape": solid panels, cards, bars, circles ("ellipse"), dividers ("line") behind or between other layers. Skip the full background; describe it in canvas.background.
        4. Give "field" (a short snake_case name) to each layer someone would change to make a new post in the same style: headlines, body text, names, dates, numbers, calls to action, photos, logos. Leave decoration without a field.
        5. palette: five hex colours (primary, secondary, accent, text, background). Where a layer uses one of them, write the token instead, such as "palette.primary".
        6. fonts: the closest heading and body fonts from this list only: #{fonts}. A text layer's style.font is "heading" or "body".

        Reply with JSON shaped like this:
        {
          "creative_box": [0, 120, 1000, 880],
          "caption": { "text": "" },
          "canvas": { "background": { "type": "solid", "color": "palette.background" } },
          "palette": { "primary": "#1D4ED8", "secondary": "#0F172A", "accent": "#FACC15", "text": "#0F172A", "background": "#FFFFFF" },
          "fonts": { "heading": "Montserrat", "body": "Inter" },
          "layers": [
            { "id": "panel", "type": "shape", "shape": "rect", "x": 40, "y": 40, "width": 920, "height": 920, "radius": 24, "fill": "palette.primary" },
            { "id": "photo", "type": "image", "x": 40, "y": 40, "width": 920, "height": 520, "fit": "cover", "radius": 24, "field": "photo", "placeholder": "Team photo" },
            { "id": "headline", "type": "text", "x": 80, "y": 600, "width": 840, "height": 200, "text": "Exact words from the image", "field": "headline",
              "style": { "font": "heading", "size": 70, "weight": 800, "color": "palette.text", "align": "left", "line_height": 1.1, "transform": "none", "max_lines": 3 } }
          ],
          "fields": [ { "key": "headline", "label": "Headline", "kind": "text", "max_chars": 60, "hint": "A short promise" } ]
        }
      PROMPT
    end

    def copy_prompt(template, fields, topic, workspace, user)
      lines = fields.map do |field|
        example = example_text(template, field)
        line = "- #{field["key"]} (#{field["label"]}, at most #{field["max_chars"]} characters)"
        line += " — example: #{example.inspect}" if example.present?
        line += " — #{field["hint"]}" if field["hint"]
        line
      end
      instructions = Ai::WritingInstructions.for(workspace, user)
      <<~PROMPT
        Write new copy for a social media graphic made from a template, for #{workspace.name}.
        #{"About the company: #{workspace.description}" if workspace.description.present?}
        #{instructions}

        Topic: #{topic}

        Fill each field below. Match the example's role, tone and length, keep within each limit, and do not invent statistics, prices or quotes.
        #{lines.join("\n")}

        Reply with one JSON object whose keys are the field names and whose values are the new text.
      PROMPT
    end

    def example_text(template, field)
      return template.definition.dig("caption", "text") if field["key"] == "caption"

      template.definition["layers"].to_a.find { |l| l["field"] == field["key"] }&.dig("text")
    end
  end
end
