class IcpSerializer
include JSONAPI::Serializer

attributes :name, :description, :criteria, :created_at, :updated_at
end

