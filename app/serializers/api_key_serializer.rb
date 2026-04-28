# frozen_string_literal: true

class ApiKeySerializer
  include JSONAPI::Serializer

  # Never expose token_digest. token_prefix helps users identify which key is which.
  attributes :name, :token_prefix, :last_used_at, :created_at
end
