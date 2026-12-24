# frozen_string_literal: true

# Reads recent comments in case a notification was missed, and settles sends a
# stopped worker left behind.
class CommentCampaignSweepJob < ApplicationJob
  queue_as :integrations
  limits_concurrency to: 1, key: "comment_campaign_sweep", duration: 10.minutes

  # Posts read per account when a campaign covers all of them.
  RECENT_POSTS = 10

  def perform
    stuck = CommentCampaignContact.where(status: "sending", updated_at: ...15.minutes.ago)
    stuck.update_all(status: "failed", error: CommentCampaignContact::UNCERTAIN, updated_at: Time.current)
    CommentCampaignContact.where(status: "pending", updated_at: ...30.minutes.ago).find_each do |contact|
      contact.touch
      CommentCampaignJob.perform_later(contact.id)
    end
    CommentCampaign.enabled.includes(:workspace, social_account: :integration).group_by(&:social_account).each do |account, campaigns|
      live = campaigns.select(&:live?)
      read(account, live) if live.any?
    end
  end

  private

  def read(account, campaigns)
    client = CommentCampaigns::Client.new(account)
    posts = campaigns.filter_map(&:post_external_id)
    posts |= client.posts.first(RECENT_POSTS).pluck(:id) if campaigns.any? { |campaign| campaign.post_external_id.nil? }
    intake = CommentCampaigns::Intake.new(account)
    posts.uniq.each { |post| client.comments(post).each { |comment| intake.comment(comment) } }
  rescue Faraday::Error, JSON::ParserError, KeyError, ArgumentError, Social::PublishError => e
    # One account's refusal must not stop the others. Bodies can hold private text.
    Rails.logger.warn("[CommentCampaigns] Comment read failed for account #{account.id}: #{e.class}")
  end
end
