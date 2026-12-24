# frozen_string_literal: true

class CommentCampaignSerializer
  include JSONAPI::Serializer

  set_type :comment_campaign
  attributes :name, :enabled, :enabled_at, :social_account_id, :post_external_id, :post_title, :post_url, :keywords,
             :match_mode, :asks, :wait_for_reply, :opening_message, :follow_message, :message, :public_reply,
             :link_url, :platform, :problems, :created_at, :updated_at

  attribute(:account_name) { |campaign| campaign.social_account&.name }
  attribute(:account_picture_url) { |campaign| campaign.social_account&.picture_url }

  attribute :counts do |campaign|
    by_status = campaign.contacts.group(:status).count
    { commented: by_status.values.sum, delivered: by_status.fetch("delivered", 0),
      waiting: by_status.values_at(*CommentCampaignContact::WAITING).compact.sum, failed: by_status.fetch("failed", 0) }
  end
end
