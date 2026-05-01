class IndustrySerializer
  include JSONAPI::Serializer

  attributes :name, :description, :criteria, :created_at
end
