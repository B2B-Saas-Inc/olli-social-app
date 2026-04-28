# frozen_string_literal: true

class AssetSerializer
  include JSONAPI::Serializer

  attributes :name, :asset_type, :url, :thumbnail_url,
             :file_format, :file_size_bytes, :tags, :created_at, :updated_at

  attribute :file_size_mb do |asset|
    asset.file_size_mb
  end

  attribute :file_url do |asset|
    if asset.file.attached?
      url_options = Rails.application.config.action_controller.default_url_options || {}
      host = url_options[:host] || 'localhost'
      port = url_options[:port] || 3000
      Rails.application.routes.url_helpers.rails_blob_url(asset.file, host: host, port: port)
    end
  end

  belongs_to :uploader, serializer: UserSerializer, record_type: :user, id_method_name: :uploaded_by_id
end
