# frozen_string_literal: true

module Figma
  # Turns one Figma frame into a Studio layout. Text stays text, and each text
  # layer becomes a field to fill in. A feed token ({{title}} and the rest) in
  # a text layer's words or name, or {{image}} in a picture's name, binds that
  # layer to the RSS feed (FeedTokens). Rectangles, ellipses and lines with one
  # plain colour become shapes. A rectangle or circle filled with a picture
  # becomes an image slot holding that picture. Everything Studio has no layer
  # for (vectors, icons, gradients on shapes, masks, anything rotated) is
  # brought in as a flat picture that Figma draws. A frame with more layers
  # than a template holds has its text-free groups flattened the same way.
  #
  # #call returns a Plan: the layout before pictures are placed, the nodes
  # Figma must draw (+renders+, layer id => node id) and the placed pictures to
  # fetch (+fills+, layer id => image ref).
  class FrameLayers
    Plan = Struct.new(:definition, :renders, :fills, :scale, keyword_init: true)

    CONTAINERS = %w[FRAME GROUP COMPONENT COMPONENT_SET INSTANCE SECTION].freeze
    SHAPES = { "RECTANGLE" => "rect", "ELLIPSE" => "ellipse", "LINE" => "line" }.freeze
    MAX_LAYERS = Studio::TemplateSchema::MAX_LAYERS
    MAX_FIELDS = Studio::TemplateSchema::MAX_FIELDS
    FULL_TURN = Math::PI * 2
    # A frame this small is drawn larger, so its text is not tiny in a post.
    SMALL_EDGE = 600
    TARGET_EDGE = 1080

    def initialize(frame)
      @frame = frame
      @box = frame["absoluteBoundingBox"]
      long = [@box["width"].to_f, @box["height"].to_f].max
      @scale = if long > Studio::TemplateSchema::MAX_CANVAS then Studio::TemplateSchema::MAX_CANVAS / long
               elsif long < SMALL_EDGE then TARGET_EDGE / long
               else 1.0
               end
    end

    def call
      build(flatten: false)
      build(flatten: true) if @layers.size > MAX_LAYERS
      if @layers.size > MAX_LAYERS
        raise Studio::TemplateSchema::Invalid,
              "This frame has #{@layers.size} layers and a template holds #{MAX_LAYERS}. " \
              "Group or flatten some of the artwork in Figma, then import it again."
      end
      raise Studio::TemplateSchema::Invalid, "This frame has nothing in it to bring in." if @layers.empty?

      Plan.new(definition: definition, renders: @renders, fills: @fills, scale: @scale)
    end

    private

    def build(flatten:)
      @flatten = flatten
      @layers = []
      @fields = []
      @renders = {}
      @fills = {}
      picture = Paints.visible(@frame["fills"]).reverse.find { |paint| paint["type"] == "IMAGE" }
      add_picture(@frame, @box, 1.0, picture, 0) if picture
      Array(@frame["children"]).each { |child| walk(child, 1.0) }
    end

    def definition
      width = (@box["width"].to_f * @scale).round
      height = (@box["height"].to_f * @scale).round
      { "canvas" => { "width" => width, "height" => height, "background" => background(width, height) },
        "layers" => @layers, "fields" => @fields }
    end

    def background(width, height)
      paint = Paints.visible(@frame["fills"]).reverse.find { |fill| fill["type"] != "IMAGE" }
      Paints.gradient(paint, width, height) || { "type" => "solid", "color" => Paints.flat(paint)&.slice(0, 7) || "#FFFFFF" }
    end

    # +opacity+ is what the node's ancestors leave of it.
    def walk(node, opacity)
      box = node["absoluteBoundingBox"]
      own = opacity * (node["opacity"] || 1).to_f
      return if node["visible"] == false || box.nil? || own < 0.01

      if flat_picture?(node) then add_render(node, opacity)
      elsif node["type"] == "TEXT" then add_text(node, box, own)
      elsif CONTAINERS.include?(node["type"]) then add_container(node, box, own)
      else add_shape(node, box, own) || add_render(node, opacity)
      end
    end

    def flat_picture?(node)
      return true if node["rotation"].to_f.abs > 0.01
      return false if node["type"] == "TEXT" || SHAPES.key?(node["type"])
      return true unless CONTAINERS.include?(node["type"])

      children = Array(node["children"])
      children.any? { |child| child["isMask"] } || (@flatten && children.size > 1 && !text_inside?(node))
    end

    def text_inside?(node)
      node["type"] == "TEXT" || Array(node["children"]).any? { |child| text_inside?(child) }
    end

    def add_container(node, box, opacity)
      paint = Paints.visible(node["fills"]).last
      if paint&.dig("type") == "IMAGE"
        add_picture(node, box, opacity, paint, node["cornerRadius"])
      elsif paint || Paints.visible(node["strokes"]).any?
        add_plain_shape(node, box, opacity, "rect", paint)
      end
      Array(node["children"]).each { |child| walk(child, opacity) }
    end

    # A shape or an image slot for a rectangle, ellipse or line; nil when it
    # needs Figma to draw it.
    def add_shape(node, box, opacity)
      fills = Paints.visible(node["fills"])
      kind = SHAPES[node["type"]]
      return nil if kind.nil? || fills.size > 1 || uneven_corners?(node) || partial_ellipse?(node)

      paint = fills.first
      if paint.nil? || paint["type"] == "SOLID"
        add_plain_shape(node, box, opacity, kind, paint)
      elsif paint["type"] == "IMAGE" && (kind == "rect" || round?(box))
        add_picture(node, box, opacity, paint, kind == "ellipse" ? box["width"].to_f / 2 : node["cornerRadius"])
      end
    end

    def add_plain_shape(node, box, opacity, kind, paint)
      stroke = Paints.visible(node["strokes"]).last
      weight = node["strokeWeight"].to_f * @scale
      fill = Paints.flat(paint)
      return true if fill.nil? && stroke.nil?

      layer = layer_for(node, box, opacity, "shape").merge("shape" => kind, "fill" => fill, "radius" => radius(node["cornerRadius"]))
      layer["stroke"] = { "color" => Paints.flat(stroke), "width" => weight.round(1) } if stroke && weight.positive?
      if kind == "line"
        # A line's box has no thickness in Figma: Studio draws it across its box.
        layer["fill"] ||= Paints.flat(stroke)
        thin = box["width"].to_f >= box["height"].to_f ? "height" : "width"
        layer[thin] = [layer[thin], weight, 1].max.round(1)
      end
      @layers << layer
    end

    def add_text(node, box, opacity)
      text = node["characters"].to_s
      return if text.strip.empty?

      style = TextStyle.new(node, @scale)
      # Tokens in the words become the binding, and a readable sample stands in
      # for them. Tokens in the layer's name bind it and keep its words.
      written = FeedTokens.text_bind(text)
      layer = layer_for(node, box, opacity, "text").merge("text" => written ? FeedTokens.plain(text) : text, "style" => style.to_h)
      widen(layer, style.align)
      add_field(layer, node, text.length > 120 ? "long_text" : "text")
      bind(layer, written || FeedTokens.text_bind(node["name"]))
      @layers << layer
    end

    # A bound layer is filled through its field, so one past the field limit stays unbound.
    def bind(layer, binding)
      layer["bind"] = binding if binding && layer["field"]
    end

    # Room for the same words in Studio's font, which may set a little wider.
    def widen(layer, align)
      extra = layer["width"] * 0.06
      layer["width"] = (layer["width"] + extra).round(1)
      layer["x"] = (layer["x"] - (align == "right" ? extra : extra / 2)).round(1) unless align == "left"
    end

    def add_picture(node, box, opacity, paint, corner)
      layer = layer_for(node, box, opacity, "image").merge(
        "fit" => paint["scaleMode"] == "FIT" ? "contain" : "cover", "radius" => radius(corner),
        "placeholder" => FeedTokens.plain(node["name"]).squish.slice(0, 80).presence
      )
      add_field(layer, node, "image")
      bind(layer, ("{{image}}" if FeedTokens.image?(node["name"])))
      @fills[layer["id"]] = paint["imageRef"] if paint["imageRef"].present?
      @layers << layer
    end

    # A picture Figma draws of the node, set where its ink is (shadows included).
    def add_render(node, opacity)
      box = node["absoluteRenderBounds"] || node["absoluteBoundingBox"]
      layer = layer_for(node, box, opacity, "image").merge("fit" => "cover")
      @renders[layer["id"]] = node["id"]
      @layers << layer
    end

    def layer_for(node, box, opacity, type)
      { "id" => "figma-#{@layers.size + 1}", "type" => type, "name" => FeedTokens.plain(node["name"]).squish.slice(0, 60).presence,
        "x" => ((box["x"].to_f - @box["x"].to_f) * @scale).round(1), "y" => ((box["y"].to_f - @box["y"].to_f) * @scale).round(1),
        "width" => [box["width"].to_f * @scale, 1].max.round(1), "height" => [box["height"].to_f * @scale, 1].max.round(1),
        "opacity" => opacity.round(3) }
    end

    # Names the field a layer fills in after its Figma layer, each name once.
    def add_field(layer, node, kind)
      return if @fields.size >= MAX_FIELDS

      name = FeedTokens.plain(node["name"]).squish
      base = Studio::TemplateSchema.layer_field_key(name) || kind
      key = base
      count = 1
      key = "#{base.slice(0, 36)}_#{count += 1}" while @fields.any? { |field| field["key"] == key }
      layer["field"] = key
      @fields << { "key" => key, "label" => name.slice(0, 60).presence, "kind" => kind }.compact
    end

    def radius(value)
      (value.to_f * @scale).round(1)
    end

    def uneven_corners?(node)
      Array(node["rectangleCornerRadii"]).uniq.size > 1
    end

    def partial_ellipse?(node)
      arc = node["arcData"]
      return false unless arc.is_a?(Hash)

      arc["innerRadius"].to_f.positive? || ((arc["endingAngle"].to_f - arc["startingAngle"].to_f).abs - FULL_TURN).abs > 0.01
    end

    def round?(box)
      (box["width"].to_f - box["height"].to_f).abs <= 1
    end
  end
end
