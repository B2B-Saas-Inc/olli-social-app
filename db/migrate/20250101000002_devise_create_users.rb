# frozen_string_literal: true

class DeviseCreateUsers < ActiveRecord::Migration[8.0]
def change
create_table :users, id: :uuid do |t|
## Database authenticatable
t.citext :email, null: false, default: ""
t.string :encrypted_password, null: false, default: ""

  ## Recoverable  
  t.string   :reset_password_token  
  t.datetime :reset_password_sent_at

  ## Rememberable  
  t.datetime :remember_created_at

  ## Trackable  
  t.integer  :sign_in_count, default: 0, null: false  
  t.datetime :current_sign_in_at  
  t.datetime :last_sign_in_at  
  t.string   :current_sign_in_ip  
  t.string   :last_sign_in_ip

  ## Confirmable  
  t.string   :confirmation_token  
  t.datetime :confirmed_at  
  t.datetime :confirmation_sent_at  
  t.citext   :unconfirmed_email

  ## Profile  
  t.string  :uid                   # Firebase UID for migration  
  t.string  :display_name  
  t.string  :photo_url  
  t.boolean :superadmin, default: false, null: false  
  t.uuid    :referred_by_id       # FK to users

  t.timestamps null: false  
end

add_index :users, :email,                unique: true  
add_index :users, :uid,                  unique: true, where: "uid IS NOT NULL"  
add_index :users, :reset_password_token, unique: true  
add_index :users, :confirmation_token,   unique: true  
add_index :users, :referred_by_id  
add_index :users, :superadmin, where: "superadmin = true"

add_foreign_key :users, :users, column: :referred_by_id, on_delete: :nullify  
end
end

