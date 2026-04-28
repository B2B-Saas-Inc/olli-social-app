# frozen_string_literal: true

class CreateInvoices < ActiveRecord::Migration[8.0]
def change
create_table :invoices, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :stripe_invoice_id
t.integer :amount_cents, default: 0, null: false
t.integer :status, null: false, default: 0 # enum: draft, open, paid, void, uncollectible
t.datetime :period_start
t.datetime :period_end
t.datetime :paid_at
t.string :invoice_url

  t.timestamps null: false  
end

add_index :invoices, :stripe_invoice_id, unique: true, where: "stripe_invoice_id IS NOT NULL"  
add_index :invoices, [:workspace_id, :created_at]  
end
end

