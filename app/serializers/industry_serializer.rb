# frozen_string_literal: true

class IndustrySerializer
include JSONAPI::Serializer

attributes :name, :description, :criteria, :created_at
end

