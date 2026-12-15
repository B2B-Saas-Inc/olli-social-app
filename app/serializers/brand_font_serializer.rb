# frozen_string_literal: true

# An uploaded brand font, flat like the brand kit it is listed in. The app
# reads the file through the API (file_path), so it never depends on the
# storage bucket allowing cross-origin font loads.
class BrandFontSerializer
  def initialize(font)
    @font = font
  end

  def as_json(*)
    {
      "id" => @font.id,
      "family" => @font.family,
      "weight" => @font.weight,
      "style" => @font.style,
      "category" => @font.category,
      "format" => @font.file_format,
      "size_bytes" => @font.file.attached? ? @font.file.blob.byte_size : nil,
      "file_path" => "/workspaces/#{@font.workspace_id}/brand_kit/fonts/#{@font.id}/file",
      "created_at" => @font.created_at
    }
  end
end
