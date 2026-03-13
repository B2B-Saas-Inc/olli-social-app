# frozen_string_literal: true

class RssFeedSerializer
  include JSONAPI::Serializer

  attributes :url, :name, :sync_status, :last_synced_at, :error_message, :created_at, :updated_at

  belongs_to :creator, serializer: UserSerializer, record_type: :user, id_method_name: :created_by_id
end
