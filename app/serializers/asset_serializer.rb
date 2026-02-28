class AssetSerializer
  include JSONAPI::Serializer

  attributes :name, :asset_type, :url, :thumbnail_url,
             :file_format, :file_size_bytes, :tags, :created_at, :updated_at

  attribute :file_size_mb do |asset|
    asset.file_size_mb
  end

  attribute :file_url do |asset|
    if asset.file.attached?
      Rails.application.routes.url_helpers.rails_blob_path(asset.file, only_path: true)
    end
  end

  belongs_to :uploader, serializer: UserSerializer, record_type: :user
end
