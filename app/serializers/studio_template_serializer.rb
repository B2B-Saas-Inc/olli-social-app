# frozen_string_literal: true

class StudioTemplateSerializer
  include JSONAPI::Serializer

  attributes :name, :status, :origin, :prompt, :failure_reason, :use_brand_kit, :renders_count, :last_used_at,
             :source_box, :created_by_id, :created_at, :updated_at

  # The list leaves the layout out; one template carries it.
  attribute :definition, if: proc { |_template, params| params && params[:detail] }

  attribute :thumbnail_url do |template|
    PublicBlobUrl.for(template.thumbnail)
  end

  attribute :source_image_url do |template|
    PublicBlobUrl.for(template.source_image)
  end

  attribute :created_by_name do |template|
    template.created_by&.display_name.presence || template.created_by&.full_name
  end
end
