# frozen_string_literal: true

class AddManualInvoiceFieldsToInvoices < ActiveRecord::Migration[8.0]
  def change
    add_column :invoices, :currency, :string, default: 'usd', null: false
    add_column :invoices, :billing_type, :string, default: 'stripe', null: false
    add_column :invoices, :description, :text
    add_column :invoices, :due_date, :date
    add_column :invoices, :po_number, :string
    add_column :invoices, :payment_method, :string
    add_index :invoices, :billing_type
  end
end
