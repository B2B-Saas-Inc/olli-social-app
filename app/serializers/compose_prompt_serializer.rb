# frozen_string_literal: true

class ComposePromptSerializer
  include JSONAPI::Serializer

  attributes :id, :workspace_id, :campaign_id, :title, :category, :body,
             :instructions, :variables, :is_system, :position, :created_at, :updated_at
end
