# frozen_string_literal: true

class CreateSupportTicketMessages < ActiveRecord::Migration[8.0]
def change
create_table :support_ticket_messages, id: :uuid do |t|
t.references :support_ticket, null: false, foreign_key: true, type: :uuid
t.references :user, null: false, foreign_key: true, type: :uuid
t.text :body, null: false

  t.datetime :created_at, null: false  
end  
end
end

