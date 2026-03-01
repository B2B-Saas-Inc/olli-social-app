module Api
  module V1
    module Admin
      class FeatureFlagsController < BaseController
        before_action :require_superadmin!
        before_action :set_flag, only: [:show, :update, :destroy, :audit_log]
        skip_before_action :set_current_workspace

        # GET /api/v1/admin/feature_flags
        def index
          features = Flipper.features.map do |feature|
            overrides_count = FeatureFlagOverride.where(flag_name: feature.name).count
            {
              id: feature.name,
              type: "feature_flag",
              attributes: {
                name: feature.name,
                enabled: feature.enabled?,
                description: Rails.cache.read("ff_desc:#{feature.name}"),
                percentage: feature.gate_values.percentage_of_actors || feature.gate_values.percentage_of_time,
                workspace_overrides_count: overrides_count,
                gate_values: feature.gate_values,
                created_at: Rails.cache.read("ff_created:#{feature.name}")
              }
            }
          end

          render json: { data: features }
        end

        # GET /api/v1/admin/feature_flags/:id
        def show
          overrides = FeatureFlagOverride.where(flag_name: @flag_name).includes(:workspace).map do |o|
            {
              id: o.id,
              workspace_id: o.workspace_id,
              workspace_name: o.workspace&.name,
              enabled: o.enabled,
              created_at: o.created_at
            }
          end

          audit_entries = AdminAuditLog
            .where(resource_type: "FeatureFlag", resource_id: @flag_name)
            .recent.limit(20).map do |log|
            {
              id: log.id,
              action: log.action,
              admin_id: log.admin_id,
              changes: log.metadata,
              created_at: log.created_at
            }
          end

          render json: {
            data: {
              id: @flag_name,
              type: "feature_flag",
              attributes: {
                name: @flag_name,
                enabled: @feature.enabled?,
                description: Rails.cache.read("ff_desc:#{@flag_name}"),
                percentage: @feature.gate_values.percentage_of_actors || @feature.gate_values.percentage_of_time,
                gate_values: @feature.gate_values,
                workspace_overrides: overrides,
                audit_log: audit_entries
              }
            }
          }
        end

        # POST /api/v1/admin/feature_flags
        def create
          flag_name = params[:name]
          description = params[:description]
          enabled = params.fetch(:enabled, true)
          percentage = params[:percentage]

          if enabled
            if percentage.present? && percentage.to_i < 100
              Flipper.enable_percentage_of_time(flag_name, percentage.to_i)
            else
              Flipper.enable(flag_name)
            end
          else
            Flipper.disable(flag_name)
          end

          Rails.cache.write("ff_desc:#{flag_name}", description) if description.present?
          Rails.cache.write("ff_created:#{flag_name}", Time.current.iso8601)

          AdminAuditLog.create!(
            admin: current_user,
            action: "create_feature_flag",
            resource_type: "FeatureFlag",
            resource_id: flag_name,
            metadata: { name: flag_name, enabled: enabled, percentage: percentage, description: description }
          )

          render json: {
            data: {
              id: flag_name,
              type: "feature_flag",
              attributes: {
                name: flag_name,
                enabled: Flipper.enabled?(flag_name),
                description: description,
                percentage: percentage
              }
            },
            message: "Feature flag created."
          }, status: :created
        end

        # PATCH /api/v1/admin/feature_flags/:id
        def update
          changes = {}

          if params.key?(:enabled)
            if params[:enabled]
              if params[:percentage].present? && params[:percentage].to_i < 100
                Flipper.enable_percentage_of_time(@flag_name, params[:percentage].to_i)
                changes[:percentage] = params[:percentage].to_i
              else
                Flipper.enable(@flag_name)
              end
            else
              Flipper.disable(@flag_name)
            end
            changes[:enabled] = params[:enabled]
          end

          if params.key?(:percentage) && !params.key?(:enabled)
            pct = params[:percentage].to_i
            if pct >= 100
              Flipper.enable(@flag_name)
            elsif pct <= 0
              Flipper.disable(@flag_name)
            else
              Flipper.enable_percentage_of_time(@flag_name, pct)
            end
            changes[:percentage] = pct
          end

          if params.key?(:description)
            Rails.cache.write("ff_desc:#{@flag_name}", params[:description])
            changes[:description] = params[:description]
          end

          AdminAuditLog.create!(
            admin: current_user,
            action: "update_feature_flag",
            resource_type: "FeatureFlag",
            resource_id: @flag_name,
            metadata: changes
          )

          render json: {
            data: {
              id: @flag_name,
              type: "feature_flag",
              attributes: {
                name: @flag_name,
                enabled: @feature.enabled?,
                description: Rails.cache.read("ff_desc:#{@flag_name}"),
                percentage: @feature.gate_values.percentage_of_actors || @feature.gate_values.percentage_of_time
              }
            }
          }
        end

        # DELETE /api/v1/admin/feature_flags/:id
        def destroy
          Flipper.remove(@flag_name)
          FeatureFlagOverride.where(flag_name: @flag_name).destroy_all
          Rails.cache.delete("ff_desc:#{@flag_name}")
          Rails.cache.delete("ff_created:#{@flag_name}")

          AdminAuditLog.create!(
            admin: current_user,
            action: "destroy_feature_flag",
            resource_type: "FeatureFlag",
            resource_id: @flag_name,
            metadata: { name: @flag_name }
          )

          render json: { message: "Feature flag removed." }, status: :ok
        end

        # GET /api/v1/admin/feature_flags/:id/audit_log
        def audit_log
          entries = AdminAuditLog
            .where(resource_type: "FeatureFlag", resource_id: @flag_name)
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

        def set_flag
          @flag_name = params[:id]
          @feature = Flipper.feature(@flag_name)
        end
      end
    end
  end
end

