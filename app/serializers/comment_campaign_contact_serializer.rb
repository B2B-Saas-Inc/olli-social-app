# frozen_string_literal: true

class CommentCampaignContactSerializer
  include JSONAPI::Serializer

  set_type :comment_campaign_contact
  attributes :name, :status, :followed, :error, :commented_at, :replied_at, :delivered_at
end
