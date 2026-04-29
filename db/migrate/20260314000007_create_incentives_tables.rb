# frozen_string_literal: true

class CreateIncentivesTables < ActiveRecord::Migration[8.0]
  def change
    # Drop tables with wrong PK type (bigint instead of uuid)
    # Must drop in reverse dependency order: point_redemptions -> user_point_balances -> incentive_rewards
    [:point_redemptions, :user_point_balances, :incentive_rewards].each do |tbl|
      if table_exists?(tbl)
        pk_type = connection.select_value("SELECT data_type FROM information_schema.columns WHERE table_name = '#{tbl}' AND column_name = 'id'")
        drop_table tbl if pk_type != 'uuid'
      end
    end

    unless table_exists?(:incentive_rewards)
      create_table :incentive_rewards, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
        t.string :name, null: false
        t.text :description
        t.string :reward_type, null: false # gift_card, cash, swag, time_off, experience
        t.integer :point_cost, null: false
        t.integer :quantity_available # nil = unlimited
        t.integer :quantity_redeemed, null: false, default: 0
        t.boolean :active, null: false, default: true
        t.jsonb :metadata, null: false, default: {}

        t.timestamps
      end
    end

    unless table_exists?(:user_point_balances)
      create_table :user_point_balances, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :user, null: false, foreign_key: true, type: :uuid, index: true
        t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
        t.integer :total_earned, null: false, default: 0
        t.integer :total_redeemed, null: false, default: 0

        t.timestamps
      end
    end

    unless index_exists?(:user_point_balances, [:user_id, :workspace_id])
      add_index :user_point_balances, [:user_id, :workspace_id], unique: true
    end

    unless table_exists?(:point_redemptions)
      create_table :point_redemptions, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :user, null: false, foreign_key: true, type: :uuid, index: true
        t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
        t.references :incentive_reward, null: false, foreign_key: true, type: :uuid, index: true
        t.integer :points_spent, null: false
        t.string :status, null: false, default: "pending" # pending, approved, fulfilled, rejected
        t.text :admin_notes
        t.references :approved_by, foreign_key: { to_table: :users }, type: :uuid, index: true
        t.datetime :approved_at
        t.datetime :fulfilled_at
        t.jsonb :metadata, null: false, default: {}

        t.timestamps
      end
    end
  end
end
