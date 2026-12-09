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

    # +file+ is an uploaded PNG the browser drew. Raises
    # ActiveRecord::RecordInvalid when the draft or asset cannot be saved.
    def save!(file:, values:, caption: nil, compose: false)
      clean = TemplateSchema.normalize_values(@template.definition, values)
      check_assets!(clean)

      ActiveRecord::Base.transaction do
        asset = create_asset!(file)
        render = @template.studio_renders.create!(asset: asset, created_by: @user, values: clean)
        draft = create_draft!(asset, caption) if compose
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
