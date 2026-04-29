# frozen_string_literal: true

class CreateTrackedProfiles < ActiveRecord::Migration[8.0]
  def change
    # Drop and recreate if table exists with wrong PK type (bigint instead of uuid)
    if table_exists?(:tracked_profiles)
      pk_type = connection.select_value("SELECT data_type FROM information_schema.columns WHERE table_name = 'tracked_profiles' AND column_name = 'id'")
      drop_table :tracked_profiles if pk_type != 'uuid'
    end

    unless table_exists?(:tracked_profiles)
      create_table :tracked_profiles, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
        t.references :added_by, foreign_key: { to_table: :users }, null: false, type: :uuid, index: true
        t.references :campaign, foreign_key: true, type: :uuid, index: true # nullable, for influencer campaigns
        t.references :user, foreign_key: true, type: :uuid, index: true # nullable, if they've connected OAuth

        t.string :profile_type, null: false # vip, influencer
        t.string :linkedin_urn
        t.string :linkedin_username
        t.string :display_name, null: false
        t.string :headline
        t.string :photo_url
        t.string :profile_url

        # Compensation (for influencer type)
        t.string :compensation_model, null: false, default: "none" # none, per_post, per_impression, flat
        t.decimal :compensation_rate, precision: 10, scale: 4, default: 0

        # Invite / OAuth status
        t.string :invite_status, default: "pending" # pending, invited, connected, declined
        t.string :invite_token
        t.datetime :invited_at
        t.datetime :connected_at
        t.datetime :last_synced_at

        t.jsonb :cached_metrics, null: false, default: {}
        t.jsonb :metadata, null: false, default: {}
        t.boolean :active, null: false, default: true

        t.timestamps
      end
    end

    unless index_exists?(:tracked_profiles, :invite_token)
      add_index :tracked_profiles, :invite_token, unique: true, where: "invite_token IS NOT NULL"
    end
    unless index_exists?(:tracked_profiles, [:workspace_id, :linkedin_urn])
      add_index :tracked_profiles, [:workspace_id, :linkedin_urn], unique: true, where: "linkedin_urn IS NOT NULL"
    end
  end
end
