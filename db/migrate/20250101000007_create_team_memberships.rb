# frozen_string_literal: true

class CreateTeamMemberships < ActiveRecord::Migration[8.0]
def change
create_table :team_memberships, id: :uuid do |t|
t.references :team, null: false, foreign_key: true, type: :uuid
t.references :user, null: false, foreign_key: true, type: :uuid

  t.datetime :created_at, null: false  
end

add_index :team_memberships, [:team_id, :user_id], unique: true  
end
end

