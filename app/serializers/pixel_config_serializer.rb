# frozen_string_literal: true

class PixelConfigSerializer
include JSONAPI::Serializer

attributes :domain, :pixel_id, :is_active, :created_at, :updated_at
end

