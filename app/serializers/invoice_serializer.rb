class InvoiceSerializer
  include JSONAPI::Serializer

  attributes :stripe_invoice_id, :amount_cents, :status,
             :period_start, :period_end, :paid_at, :invoice_url,
             :created_at

  attribute :amount_dollars do |invoice|
    invoice.amount_dollars
  end
end
