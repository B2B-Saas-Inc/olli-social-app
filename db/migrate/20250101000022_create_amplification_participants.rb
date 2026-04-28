# frozen_string_literal: true

class CreateAmplificationParticipants < ActiveRecord::Migration[8.0]
def change
create_table :amplification_participants, id: :uuid do |t|
t.references :amplification_post, null: false, foreign_key: true, type: :uuid
t.references :user, null: false, foreign_key: true, type: :uuid

  t.datetime :created_at, null: false  
end

add_index :amplification_participants, [:amplification_post_id, :user_id],  
          unique: true, name: "idx_amp_participants_unique"  
end
end

