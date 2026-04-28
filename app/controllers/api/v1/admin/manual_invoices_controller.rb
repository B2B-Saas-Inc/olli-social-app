# frozen_string_literal: true

module Api
  module V1
    module Admin
      class ManualInvoicesController < BaseController
        before_action :require_superadmin!
        skip_before_action :set_current_workspace

        # POST /api/v1/admin/workspaces/:workspace_id/manual_invoices
        def create
          workspace = Workspace.find(params[:workspace_id])
          invoice = workspace.invoices.create!(
            amount_cents: params[:amount_cents],
            currency: params[:currency] || 'usd',
            status: params[:status] || :open,
            period_start: params[:period_start],
            period_end: params[:period_end],
            po_number: params[:po_number],
            billing_type: 'manual',
            description: params[:description],
            due_date: params[:due_date]
          )

          AdminAuditLog.create!(
            admin: current_user,
            action: "create_manual_invoice",
            resource_type: "Invoice",
            resource_id: invoice.id,
            metadata: { workspace_id: workspace.id, amount_cents: invoice.amount_cents }
          )

          render json: { data: invoice_json(invoice) }, status: :created
        end

        # PATCH /api/v1/admin/workspaces/:workspace_id/manual_invoices/:id/mark_paid
        def mark_paid
          invoice = Invoice.find(params[:id])
          invoice.update!(
            status: :paid,
            paid_at: params[:paid_at] || Time.current,
            payment_method: params[:payment_method]
          )

          AdminAuditLog.create!(
            admin: current_user,
            action: "mark_invoice_paid",
            resource_type: "Invoice",
            resource_id: invoice.id,
            metadata: { payment_method: params[:payment_method] }
          )

          render json: { data: invoice_json(invoice) }
        end

        private

        def invoice_json(invoice)
          {
            id: invoice.id,
            type: "invoice",
            attributes: {
              amount_cents: invoice.amount_cents,
              currency: invoice.try(:currency),
              status: invoice.status,
              billing_type: invoice.try(:billing_type),
              description: invoice.try(:description),
              po_number: invoice.try(:po_number),
              due_date: invoice.try(:due_date),
              period_start: invoice.period_start,
              period_end: invoice.period_end,
              paid_at: invoice.paid_at,
              payment_method: invoice.try(:payment_method),
              workspace_id: invoice.workspace_id,
              created_at: invoice.created_at,
              updated_at: invoice.updated_at
            }
          }
        end
      end
    end
  end
end
