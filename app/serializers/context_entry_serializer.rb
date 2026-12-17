# frozen_string_literal: true

class ContextEntrySerializer
  include JSONAPI::Serializer

  attributes :id, :kind, :title, :body, :status, :source_type, :source_ref, :author_id, :created_by_id,
             :created_by_agent, :approved_by_id, :approved_at, :confidence, :expires_at, :supersedes_id,
             :retired_at, :retired_reason, :created_at, :updated_at

  attribute :author_name do |entry|
    entry.author&.full_name
  end

  # Settings entries change in Settings, not here.
  attribute :editable do |entry|
    !entry.from_setting? && entry.status.in?(%w[active proposed])
  end
end
