# frozen_string_literal: true

class AmplificationPostSerializer
  include JSONAPI::Serializer

  attributes :original_post_id, :platform, :content_preview, :target_audience,
             :post_url, :live_links, :metrics, :created_at, :updated_at

  attribute :participant_count do |object|
    object.participant_count
  end

  attribute :submitted_by do |object|
    user = object.submitted_by
    next unless user

    {
      id: user.id,
      display_name: user.display_name || user.full_name,
      photo_url: user.photo_url
    }
  end

  attribute :participants do |object|
    object.amplification_participants.includes(:user).map do |ap|
      {
        id: ap.user.id,
        display_name: ap.user.display_name || ap.user.full_name,
        photo_url: ap.user.photo_url,
        participated_at: ap.created_at.iso8601
      }
    end
  end

  attribute :current_user_participated do |object, params|
    if params[:current_user]
      object.user_participated?(params[:current_user])
    else
      false
    end
  end
end
