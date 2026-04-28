# frozen_string_literal: true

class CreateReferrals < ActiveRecord::Migration[8.0]
def change
create_table :referrals, id: :uuid do |t|
t.uuid :referrer_id, null: false
t.uuid :referred_user_id, null: false
t.integer :status, null: false, default: 0 # enum: pending, completed, rewarded
t.datetime :rewarded_at

  t.timestamps null: false  
end

add_index :referrals, :referrer_id  
add_index :referrals, :referred_user_id  
add_index :referrals, [:referrer_id, :referred_user_id], unique: true

add_foreign_key :referrals, :users, column: :referrer_id  
add_foreign_key :referrals, :users, column: :referred_user_id  
end
end

