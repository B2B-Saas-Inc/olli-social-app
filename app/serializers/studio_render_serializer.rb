# frozen_string_literal: true

class StudioRenderSerializer
  include JSONAPI::Serializer

  attributes :values, :asset_id, :studio_template_id, :created_by_id, :created_at

  attribute :image_url do |render|
    PublicBlobUrl.for(render.asset.file)
  end
end
