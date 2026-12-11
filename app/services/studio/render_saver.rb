# frozen_string_literal: true

module Studio
  # Keeps the images made from a template: Library assets tagged "studio", one
  # per size, stacked under the main design's size; a render row with the
  # values they were made from; and, when asked, a draft that opens the stack
  # in Compose, where each network gets the size that fits it.
  class RenderSaver
    TAG = "studio"
    SHAPES = TemplateSchema::Sizes::SIZE_SHAPES

    # A file that is not one of the template's sizes.
    class Refused < StandardError; end

    Result = Struct.new(:render, :asset, :draft, keyword_init: true)

    def initialize(template:, user:)
      @template = template
      @workspace = template.workspace
      @user = user
    end

    # +files+ are uploaded JPEGs (or PNGs) the browser drew, or the hashes
    # Studio::ServerRender#call makes (an +io+ with the JPEG, among other keys):
    # the main design first, then any of the other standard shapes, each once. +feed_item+ is
    # the RSS item they were filled from, whose link the draft carries. Raises
    # Refused for a file of the wrong size, and ActiveRecord::RecordInvalid when
    # the draft or an asset cannot be saved.
    def save!(files:, values:, caption: nil, compose: false, feed_item: nil)
      clean = TemplateSchema.normalize_values(@template.definition, values)
      check_assets!(clean)
      check_feed_items!(clean)
      sized = check_sizes!(files)

      ActiveRecord::Base.transaction do
        stamp = Time.current.strftime("%Y-%m-%d %H.%M")
        main, *others = sized.map { |file, size| create_asset!(file, size, stamp, stacked: sized.size > 1) }
        others.each { |asset| asset.update!(rendition_of_id: main.id) }
        render = @template.studio_renders.create!(asset: main, created_by: @user, values: clean, rss_feed_item: feed_item)
        draft = create_draft!(main, with_link(caption, feed_item)) if compose
        @template.touch_used!
        Result.new(render: render, asset: main, draft: draft)
      end
    end

    private

    # Image values must be images in this workspace.
    def check_assets!(values)
      ids = TemplateSchema.asset_ids({}, values)
      found = @workspace.assets.asset_type_image.where(id: ids).count
      raise ActiveRecord::RecordNotFound, "An image in this design is not in the Library." if found != ids.size
    end

    # Pictures taken from RSS items must be items of this workspace.
    def check_feed_items!(values)
      ids = TemplateSchema.feed_item_ids(values)
      found = @workspace.rss_feed_items.where(id: ids).count
      raise ActiveRecord::RecordNotFound, "A feed item in this design is no longer available." if found != ids.size
    end

    # The post text with the item's link at the end, unless it already has it.
    # Compose shortens and tags links as it does for any post.
    def with_link(caption, feed_item)
      text = caption.to_s.strip
      link = feed_item&.url.to_s.strip
      return text if link.blank? || text.include?(link)

      [text.presence, link].compact.join("\n\n")
    end

    # Each file with its [width, height, shape, ImageHeader::Header]. In a
    # stack, the first has the main design's shape and each other is a
    # different standard shape. A single file is kept as it comes.
    def check_sizes!(files)
      refuse "Make at least one image." if files.empty?
      refuse "Make at most #{SHAPES.size + 1} sizes at once." if files.size > SHAPES.size + 1

      sized = files.map do |file|
        header = ImageHeader.read(io_of(file)) || refuse("An image could not be read.")
        [file, [header.width, header.height, TemplateSchema.shape_key(header.width, header.height), header]]
      end
      check_stack!(sized.map(&:last)) if sized.size > 1
      sized
    end

    def check_stack!(sizes)
      canvas = @template.definition["canvas"] || {}
      (main_width, main_height, main_shape), *others = sizes
      unless same_shape?(main_width, main_height, canvas["width"], canvas["height"])
        refuse "The first image must have the template's own shape, #{canvas["width"]} × #{canvas["height"]}."
      end
      shapes = others.map { |_width, _height, shape| shape }
      return if shapes.none?(&:nil?) && shapes.exclude?(main_shape) && shapes.uniq.size == shapes.size

      refuse "Each other size must be a different one of #{SHAPES.keys.to_sentence}."
    end

    def same_shape?(width, height, other_width, other_height)
      return false unless other_width.to_f.positive? && other_height.to_f.positive?

      (((width.to_f / height) / (other_width.to_f / other_height)) - 1).abs < 0.02
    end

    # The readable part of an uploaded file or of a ServerRender result.
    def io_of(file)
      file.is_a?(Hash) ? file[:io] : file
    end

    def refuse(message)
      raise Refused, message
    end

    def create_asset!(file, size, stamp, stacked:)
      width, height, shape, header = size
      name = [@template.name, stamp].join(" ")
      name = [name, shape || "#{width} × #{height}"].join(" · ") if stacked
      asset = @workspace.assets.build(uploaded_by_id: @user.id, asset_type: :image, tags: [TAG], name: name.slice(0, 255))
      # The type is the one the bytes show, so networks get what the Library says.
      asset.file.attach(io: io_of(file), filename: "#{@template.name.parameterize.presence || "studio"}-#{width}x#{height}.#{header.extension}",
                        content_type: header.content_type)
      # The size is known from the header, so Compose can fit it at once.
      asset.file.blob.metadata = asset.file.blob.metadata.merge("width" => width, "height" => height,
                                                                "identified" => true, "analyzed" => true)
      asset.save!
      blob = asset.file.blob
      asset.update_columns(file_size_bytes: blob.byte_size, file_format: blob.content_type)
      asset
    end

    def create_draft!(asset, caption)
      @workspace.drafts.create!(user: @user, content: caption.to_s.strip, media_asset: asset)
    end
  end
end
