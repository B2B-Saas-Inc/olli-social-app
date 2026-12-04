class AssetSerializer
  include JSONAPI::Serializer

  attributes :name, :asset_type, :url, :thumbnail_url,
             :file_format, :file_size_bytes, :tags, :created_at, :updated_at

  attribute :file_size_mb do |asset|
    asset.file_size_mb
  end

  attribute :file_url do |asset|
    PublicBlobUrl.for(asset.file)
  end

  belongs_to :uploader, serializer: UserSerializer, record_type: :user, id_method_name: :uploaded_by_id
end
