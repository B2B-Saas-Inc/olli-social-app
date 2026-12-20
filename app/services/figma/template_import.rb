# frozen_string_literal: true

module Figma
  # Fills in the Studio template started for a Figma frame: reads the frame
  # with the person's Figma sign-in, lays it out as Studio layers
  # (FrameLayers), saves each picture it needs to the Library, and keeps a
  # picture of the frame as the template's source to compare against. Raises
  # Figma::Error or Studio::TemplateSchema::Invalid with a message for the
  # person. No AI request is made.
  class TemplateImport
    TAGS = %w[studio figma].freeze
    # The frame's own picture is drawn no larger than this on its long edge.
    PREVIEW_EDGE = 2400.0

    def initialize(template:, user:)
      @template = template
      @workspace = template.workspace
      @user = user
      @file_key = template.source_ref["file_key"].to_s
      @node_id = template.source_ref["node_id"].to_s
    end

    def call
      frame = client.node(@file_key, @node_id)
      raise Error, "Figma has nothing at that link. Copy the link to the frame again." unless frame
      raise Error, "That link is to a page, not a frame. #{Link::HELP}" unless frame["absoluteBoundingBox"].is_a?(Hash)

      plan = FrameLayers.new(frame).call
      addresses = client.renders(@file_key, (plan.renders.values + [frame["id"]]).uniq, scale: export_scale(frame, plan.scale))
      placed = plan.fills.any? ? client.image_fills(@file_key) : {}
      layers = plan.definition["layers"].filter_map { |layer| with_picture(layer, plan, addresses, placed) }
      definition = Studio::TemplateSchema.normalize(plan.definition.merge("layers" => layers))

      keep_source(addresses[frame["id"]])
      Studio::TemplateBuild.finish!(@template, definition: definition, name: name_for(frame), source_box: [0.0, 0.0, 1.0, 1.0])
    end

    private

    def client
      connection = @workspace.figma_connections.find_by(user_id: @user.id)
      raise Error, "Connect your Figma account first." unless connection

      @client ||= Client.new(connection)
    end

    # Pictures are drawn at twice the size they are placed at, within what the
    # frame's own picture may be.
    def export_scale(frame, scale)
      long = [frame.dig("absoluteBoundingBox", "width").to_f, frame.dig("absoluteBoundingBox", "height").to_f, 1].max
      [scale * 2, PREVIEW_EDGE / long].min.clamp(0.1, 4.0)
    end

    # The layer with its picture in the Library. A drawn picture that could not
    # be fetched is left out; a picture slot stays, empty.
    def with_picture(layer, plan, addresses, placed)
      id = layer["id"]
      if plan.renders.key?(id)
        asset = asset_from(addresses[plan.renders[id]], layer["name"])
        asset && layer.merge("asset_id" => asset.id)
      elsif plan.fills.key?(id)
        asset = asset_from(placed[plan.fills[id]], layer["name"])
        asset ? layer.merge("asset_id" => asset.id) : layer
      else
        layer
      end
    end

    # One Library image per address, however many layers use it.
    def asset_from(address, name)
      return nil if address.blank?

      @assets ||= {}
      return @assets[address] if @assets.key?(address)

      bytes = PictureFetch.call(address)
      @assets[address] = bytes && create_asset!(bytes, name.presence || "Figma picture")
    end

    def create_asset!(bytes, name)
      header = Studio::ImageHeader.read(StringIO.new(bytes))
      return nil unless header

      title = "#{@template.name} · #{name}".slice(0, 255)
      asset = @workspace.assets.build(uploaded_by_id: @user.id, asset_type: :image, tags: TAGS, name: title)
      asset.file.attach(io: StringIO.new(bytes), filename: "#{name.parameterize.presence || "figma"}.#{header.extension}",
                        content_type: header.content_type)
      asset.file.blob.metadata = asset.file.blob.metadata.merge("width" => header.width, "height" => header.height,
                                                                "identified" => true, "analyzed" => true)
      asset.save!
      asset.update_columns(file_size_bytes: asset.file.blob.byte_size, file_format: asset.file.blob.content_type)
      asset
    end

    def keep_source(address)
      bytes = PictureFetch.call(address)
      return unless bytes && bytes.bytesize <= StudioTemplate::MAX_SOURCE_BYTES

      type = Marcel::MimeType.for(StringIO.new(bytes))
      @template.source_image.attach(io: StringIO.new(bytes), filename: "figma-frame.#{type == "image/jpeg" ? "jpg" : "png"}",
                                    content_type: type)
    end

    # The frame's name, unless the person named the template themselves.
    def name_for(frame)
      return @template.name unless @template.name == Studio::TemplateStart::FIGMA_NAME

      frame["name"].to_s.squish.slice(0, 120).presence || @template.name
    end
  end
end
