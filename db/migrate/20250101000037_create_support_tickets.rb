# frozen_string_literal: true

class CreateSupportTickets < ActiveRecord::Migration[8.0]
def change
create_table :support_tickets, id: :uuid do |t|
t.references :user, null: false, foreign_key: true, type: :uuid
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :subject, null: false
t.integer :status, null: false, default: 0 # enum: open, in_progress, resolved, closed

  t.timestamps null: false  
end

add_index :support_tickets, [:workspace_id, :status]  
add_index :support_tickets, [:user_id, :created_at]  
end
end

