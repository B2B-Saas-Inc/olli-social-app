# frozen_string_literal: true

class CreateProductMemberships < ActiveRecord::Migration[8.1]
  def change
    create_table :product_memberships, id: :uuid do |t|
      t.uuid :product_id, null: false
      t.uuid :user_id, null: false

      t.datetime :created_at, null: false
    end
    add_index :product_memberships, [:product_id, :user_id], unique: true
    add_index :product_memberships, :user_id
    add_foreign_key :product_memberships, :products
    add_foreign_key :product_memberships, :users
  end
end
