# frozen_string_literal: true

# Shared records stay when their author's account is deleted, and follower
# history stays when the connection it was read from goes with it.
class AllowRecordsToOutliveDeletedUsers < ActiveRecord::Migration[8.1]
  COLUMNS = {
    amplification_posts: :submitted_by_id,
    assets: :uploaded_by_id,
    campaigns: :created_by_id,
    follower_snapshots: :integration_id,
    icps: :created_by_id,
    industries: :created_by_id,
    point_redemptions: :user_id,
    products: :created_by_id,
    rss_feeds: :creator_id,
    support_ticket_messages: :user_id,
    teams: :created_by_id,
    tracked_profiles: :added_by_id,
    workspace_invitations: :invited_by_id
  }.freeze

  def change
    COLUMNS.each { |table, column| change_column_null table, column, true }
  end
end
