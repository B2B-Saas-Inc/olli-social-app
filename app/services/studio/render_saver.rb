# frozen_string_literal: true

module Studio
  # Keeps an image made from a template: a Library asset tagged "studio", a
  # render row with the values it was made from and, when asked, a draft that
  # opens it in Compose.
  class RenderSaver
    TAG = "studio"

    Result = Struct.new(:render, :asset, :draft, keyword_init: true)

    def initialize(template:, user:)
      @template = template
      @workspace = template.workspace
      @user = user
    end

    # +file+ is an uploaded PNG the browser drew; +feed_item+ the RSS item it
    # was filled from, whose link the draft carries. Raises
    # ActiveRecord::RecordInvalid when the draft or asset cannot be saved.
    def save!(file:, values:, caption: nil, compose: false, feed_item: nil)
      clean = TemplateSchema.normalize_values(@template.definition, values)
      check_assets!(clean)
      check_feed_items!(clean)

      ActiveRecord::Base.transaction do
        asset = create_asset!(file)
        render = @template.studio_renders.create!(asset: asset, created_by: @user, values: clean,
                                                  rss_feed_item: feed_item)
        draft = create_draft!(asset, with_link(caption, feed_item)) if compose
        @template.touch_used!
        Result.new(render: render, asset: asset, draft: draft)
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

    def create_asset!(file)
      asset = @workspace.assets.build(uploaded_by_id: @user.id, asset_type: :image, tags: [TAG],
                                      name: "#{@template.name} #{Time.current.strftime("%Y-%m-%d %H.%M")}".slice(0, 255))
      asset.file.attach(io: file, filename: "#{@template.name.parameterize.presence || "studio"}.png",
                        content_type: "image/png")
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
