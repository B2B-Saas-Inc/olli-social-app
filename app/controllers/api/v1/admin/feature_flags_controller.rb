# frozen_string_literal: true

module Api
  module V1
    module Admin
      class FeatureFlagsController < BaseController
        before_action :require_superadmin!
        skip_before_action :set_current_workspace

        # GET /api/v1/admin/feature_flags
        def index
          result = FeatureFlagService.list_flags
          flags = (result["results"] || []).map { |f| serialize_flag(f) }
          render json: { data: flags }
        end

        # GET /api/v1/admin/feature_flags/:id
        def show
          flag = FeatureFlagService.get_flag(params[:id])
          return render_error("Feature flag not found.", status: :not_found) unless flag

          audit_entries = AdminAuditLog
            .where(resource_type: "FeatureFlag", resource_id: params[:id])
            .recent.limit(20).map do |log|
            {
              id: log.id,
              action: log.action,
              admin_id: log.admin_id,
              changes: log.metadata,
              created_at: log.created_at
            }
          end

          data = serialize_flag(flag)
          data[:attributes][:audit_log] = audit_entries
          # Include PostHog URL for direct management
          data[:attributes][:posthog_url] = flag["_posthogUrl"] || "https://us.posthog.com/project/#{ENV['POSTHOG_PROJECT_ID']}/feature_flags/#{flag['id']}"

          render json: { data: data }
        end

        # POST /api/v1/admin/feature_flags
        def create
          flag_name = params[:name]
          description = params[:description]
          enabled = params.fetch(:enabled, true)
          percentage = params[:percentage]&.to_i || 100

          result = FeatureFlagService.create_flag(
            key: flag_name,
            name: flag_name.titleize,
            description: description,
            active: enabled,
            rollout_percentage: percentage
          )

          AdminAuditLog.create!(
            admin: current_user,
            action: "create_feature_flag",
            resource_type: "FeatureFlag",
            resource_id: flag_name,
            metadata: { name: flag_name, enabled: enabled, percentage: percentage, description: description }
          )

          render json: { data: serialize_flag(result), message: "Feature flag created." }, status: :created
        end

        # PATCH /api/v1/admin/feature_flags/:id
        def update
          flag = FeatureFlagService.get_flag(params[:id])
          return render_error("Feature flag not found.", status: :not_found) unless flag

          changes = {}
          update_args = {}

          if params.key?(:enabled)
            update_args[:active] = params[:enabled]
            changes[:enabled] = params[:enabled]
          end

          if params.key?(:percentage)
            update_args[:rollout_percentage] = params[:percentage].to_i
            changes[:percentage] = params[:percentage].to_i
          end

          if params.key?(:description)
            update_args[:description] = params[:description]
            changes[:description] = params[:description]
          end

          result = FeatureFlagService.update_flag(flag["id"], **update_args)

          AdminAuditLog.create!(
            admin: current_user,
            action: "update_feature_flag",
            resource_type: "FeatureFlag",
            resource_id: params[:id],
            metadata: changes
          )

          render json: { data: serialize_flag(result) }
        end

        # DELETE /api/v1/admin/feature_flags/:id
        def destroy
          flag = FeatureFlagService.get_flag(params[:id])
          return render_error("Feature flag not found.", status: :not_found) unless flag

          FeatureFlagService.delete_flag(flag["id"])

          AdminAuditLog.create!(
            admin: current_user,
            action: "destroy_feature_flag",
            resource_type: "FeatureFlag",
            resource_id: params[:id],
            metadata: { name: params[:id] }
          )

          render json: { message: "Feature flag removed." }, status: :ok
        end

        # GET /api/v1/admin/feature_flags/:id/audit_log
        def audit_log
          entries = AdminAuditLog
            .where(resource_type: "FeatureFlag", resource_id: params[:id])
            .recent.limit(50).map do |log|
            {
              id: log.id,
              action: log.action,
              admin_id: log.admin_id,
              changes: log.metadata,
              created_at: log.created_at
            }
          end

          render json: { data: entries }
        end

        private

        def serialize_flag(flag)
          rollout = flag.dig("filters", "groups", 0, "rollout_percentage")
          active = flag["active"]

          # The list endpoint may omit filters — derive rollout from active status
          rollout = 100 if rollout.nil? && active

          {
            id: flag["key"],
            type: "feature_flag",
            attributes: {
              name: flag["key"],
              enabled: active,
              description: flag["description"].presence,
              percentage: active ? (rollout || 100) : 0,
              created_at: flag["created_at"]
            }
          }
        end
      end
    end
  end
end
