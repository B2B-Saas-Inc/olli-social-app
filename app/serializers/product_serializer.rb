class ProductSerializer
include JSONAPI::Serializer

attributes :name, :description, :metadata, :created_at, :updated_at
end

