# frozen_string_literal: true

class CreateIncentivesTables < ActiveRecord::Migration[8.0]
  def change
    create_table :incentive_rewards do |t|
      t.references :workspace, null: false, foreign_key: true, index: true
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

    create_table :user_point_balances do |t|
      t.references :user, null: false, foreign_key: true, index: true
      t.references :workspace, null: false, foreign_key: true, index: true
      t.integer :total_earned, null: false, default: 0
      t.integer :total_redeemed, null: false, default: 0

      t.timestamps
    end

    add_index :user_point_balances, [:user_id, :workspace_id], unique: true

    create_table :point_redemptions do |t|
      t.references :user, null: false, foreign_key: true, index: true
      t.references :workspace, null: false, foreign_key: true, index: true
      t.references :incentive_reward, null: false, foreign_key: true, index: true
      t.integer :points_spent, null: false
      t.string :status, null: false, default: "pending" # pending, approved, fulfilled, rejected
      t.text :admin_notes
      t.references :approved_by, foreign_key: { to_table: :users }, index: true
      t.datetime :approved_at
      t.datetime :fulfilled_at
      t.jsonb :metadata, null: false, default: {}

      t.timestamps
    end
  end
end
