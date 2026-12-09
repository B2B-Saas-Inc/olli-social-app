class AssetSerializer
  include JSONAPI::Serializer

  attributes :name, :asset_type, :url,
             :file_format, :file_size_bytes, :tags, :created_at, :updated_at,
             :thumbnail_kind, :preview_status, :rendition_of_id

  attribute :file_size_mb do |asset|
    asset.file_size_mb
  end

  attribute :file_url do |asset|
    PublicBlobUrl.for(asset.file)
  end

  # The stored thumbnail (first frame, cover or og:image) when there is one,
  # else the address someone typed in.
  attribute :thumbnail_url do |asset|
    PublicBlobUrl.for(asset.thumbnail) || asset[:thumbnail_url]
  end

  attribute :width do |asset|
    asset.dimensions[:width]
  end

  attribute :height do |asset|
    asset.dimensions[:height]
  end

  attribute :duration do |asset|
    asset.dimensions[:duration]
  end

  # Every size of this video, main first. Empty for an asset with one size.
  attribute :renditions do |asset|
    group = asset.group
    next [] if group.one?

    group.map do |member|
      {
        id: member.id, name: member.name, main: member.rendition_of_id.nil?,
        file_format: member.file_format, file_size_bytes: member.file_size_bytes,
        file_url: PublicBlobUrl.for(member.file),
        thumbnail_url: PublicBlobUrl.for(member.thumbnail) || member[:thumbnail_url],
        **member.dimensions
      }
    end
  end

  belongs_to :uploader, serializer: UserSerializer, record_type: :user, id_method_name: :uploaded_by_id
end
