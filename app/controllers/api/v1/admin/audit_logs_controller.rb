# frozen_string_literal: true

module Api
  module V1
    module Admin
      class AuditLogsController < BaseController
        before_action :require_superadmin!
        skip_before_action :set_current_workspace

        # GET /api/v1/admin/audit_logs
        def index
          logs = AdminAuditLog.includes(:admin).recent

          logs = logs.by_admin(params[:admin_id]) if params[:admin_id].present?
          logs = logs.by_action(params[:action_type]) if params[:action_type].present?
          logs = logs.by_resource(params[:resource_type], params[:resource_id]) if params[:resource_type].present?

          pagy, records = paginate(logs)

          log_data = records.map do |log|
            {
              id: log.id,
              type: "admin_audit_log",
              attributes: {
                action: log.action,
                resource_type: log.resource_type,
                resource_id: log.resource_id,
                changes: log.metadata,
                admin_id: log.admin_id,
                admin_email: log.admin&.email,
                admin_name: log.admin&.display_name,
                created_at: log.created_at
              }
            }
          end

          render json: { data: log_data, meta: pagination_meta(pagy) }
        end
      end
    end
  end
end

