# frozen_string_literal: true

class ICPSerializer
include JSONAPI::Serializer

attributes :name, :description, :criteria, :created_at, :updated_at
end

