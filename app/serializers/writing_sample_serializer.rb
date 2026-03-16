# frozen_string_literal: true

class WritingSampleSerializer
  include JSONAPI::Serializer

  attributes :id, :user_id, :workspace_id, :title, :content, :platform, :created_at, :updated_at
end
