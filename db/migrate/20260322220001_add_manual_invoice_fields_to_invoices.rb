class AddManualInvoiceFieldsToInvoices < ActiveRecord::Migration[8.0]
  def change
    unless column_exists?(:invoices, :currency)
      add_column :invoices, :currency, :string, default: 'usd', null: false
    end
    unless column_exists?(:invoices, :billing_type)
      add_column :invoices, :billing_type, :string, default: 'stripe', null: false
    end
    unless column_exists?(:invoices, :description)
      add_column :invoices, :description, :text
    end
    unless column_exists?(:invoices, :due_date)
      add_column :invoices, :due_date, :date
    end
    unless column_exists?(:invoices, :po_number)
      add_column :invoices, :po_number, :string
    end
    unless column_exists?(:invoices, :payment_method)
      add_column :invoices, :payment_method, :string
    end
    unless index_exists?(:invoices, :billing_type)
      add_index :invoices, :billing_type
    end
  end
end
