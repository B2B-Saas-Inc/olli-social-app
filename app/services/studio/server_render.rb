# frozen_string_literal: true

module Studio
  # Draws a Studio template with given values on the server, with libvips, as
  # src/lib/studio/draw.ts draws it in the browser: one JPEG for the main
  # design and one for each other standard post shape, ready for
  # RenderSaver#save!. Text is set with Pango from the fonts in
  # vendor/fonts/studio and the brand kit's own (BrandFontFiles); a font the
  # server does not have falls back to Inter.
  #
  #   render = Studio::ServerRender.new(template: template)
  #   values = render.values_for_feed_item(item)
  #   files  = render.call(values: values)
  #   Studio::RenderSaver.new(template: template, user: user).save!(files: files, values: values, feed_item: item)
  #
  # Use one instance for the values and the files: a picture fetched for
  # values_for_item is kept on the instance.
  class ServerRender
    # Each JPEG is encoded at the best quality that keeps it under Bluesky's
    # limit, as src/lib/studio/encode.ts does.
    MAX_BYTES = 950_000
    QUALITIES = [92, 86, 80, 74, 68, 62].freeze

    def self.solid(width, height, hex)
      r, g, b, alpha = Color.rgba(hex)
      Vips::Image.black(width, height, bands: 4).new_from_image([r, g, b, (alpha * 255).round]).copy(interpretation: :srgb)
    end

    def initialize(template:)
      @template = template
      @workspace = template.workspace
      @definition = template.definition
      @pictures = Pictures.new(@workspace)
    end

    # [{ size:, io:, filename:, content_type:, width:, height: }], the main
    # design first. +values+ are fill-in values as RenderSaver takes them.
    def call(values: {})
      values = initial_values.merge(TemplateSchema.deep_stringify(values.to_h))
      theme = self.theme
      Sizes.of(@definition).map do |view|
        image = Painter.new(definition: view.definition, values: values, theme: theme, pictures: @pictures).call
        encode(image, view.key)
      end
    end

    # A small PNG of the main design with its sample content, for the template
    # list, when no browser has drawn one.
    def thumbnail(max_edge: 640)
      view = Sizes.of(@definition).first
      image = Painter.new(definition: view.definition, values: initial_values, theme: theme, pictures: @pictures).call
      scale = [max_edge.to_f / [image.width, image.height].max, 1.0].min
      image = image.resize(scale) if scale < 1
      image.flatten(background: [255, 255, 255]).cast(:uchar).pngsave_buffer(compression: 9, strip: true)
    end

    # The values for an RSS item, as the browser's feed fill makes them.
    def values_for_feed_item(item)
      picture = ({ "feed_item_id" => item.id } if item.og_image_url.present? || item.studio_image.attached?)
      fill(title: item.title, description: item.description, link: item.url, author: item.author,
           published_at: item.published_at, feed_name: item.rss_feed&.name, image: picture)
    end

    # The same from plain fields, for an automation that has no RSS item. A
    # picture is fetched from +image_url+ the way an item's is; when there is
    # none, or it cannot be fetched, the template does what it does for an item
    # without a picture.
    def values_for_item(title:, url: nil, summary: nil, image_url: nil)
      bytes = PictureFetch.call(image_url)
      picture = ({ "image_url" => image_url.to_s.strip } if bytes)
      @pictures.keep(image_url.to_s.strip, bytes) if bytes
      fill(title: title, description: summary, link: url, image: picture)
    end

    private

    def fill(item)
      FeedFill.new(@definition, item.merge(description: strip_html(item[:description]))).call
    end

    def initial_values
      FeedFill.new(@definition, {}).initial_values
    end

    def strip_html(text)
      return text unless text.to_s.include?("<")

      Nokogiri::HTML.fragment(text.to_s).text
    end

    # The palette, fonts and logo it is drawn with: the workspace's brand kit
    # when the template uses it and the kit has been set up.
    def theme
      kit = BrandKit.new(@workspace).to_h if @template.use_brand_kit
      if kit && kit["configured"]
        { palette: kit["palette"], fonts: kit["fonts"], logo_asset_id: kit["logo_asset_id"],
          font_names: BrandFontFiles.prepare(@workspace, kit["font_sources"]) }
      else
        { palette: @definition["palette"], fonts: @definition["fonts"], logo_asset_id: nil }
      end
    end

    def encode(image, key)
      flat = image.flatten(background: [255, 255, 255]).cast(:uchar)
      bytes = nil
      QUALITIES.each do |quality|
        bytes = flat.jpegsave_buffer(Q: quality, strip: true)
        break if bytes.bytesize <= MAX_BYTES
      end
      name = "#{@template.name.parameterize.presence || "studio"}-#{key.tr(":", "x")}.jpg"
      { size: key, io: StringIO.new(bytes), filename: name, content_type: "image/jpeg", width: flat.width, height: flat.height }
    end
  end
end
