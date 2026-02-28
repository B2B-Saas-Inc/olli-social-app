# frozen_string_literal: true

class AmplificationPostSerializer
  include JSONAPI::Serializer

  attributes :original_post_id, :platform, :content_preview, :target_audience,
             :post_url, :metrics, :created_at, :updated_at

  attribute :participant_count do |object|
    object.participant_count
  end

  attribute :submitter do |object|
    user = object.submitted_by
    {
      id: user.id,
      display_name: user.display_name || user.full_name,
      photo_url: user.photo_url,
      email: user.email
    }
  end

  attribute :current_user_participated do |object, params|
    if params[:current_user]
      object.user_participated?(params[:current_user])
    else
      false
    end
  end
end
