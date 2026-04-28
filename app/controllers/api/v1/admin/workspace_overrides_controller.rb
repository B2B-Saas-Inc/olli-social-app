# frozen_string_literal: true

module Api
  module V1
    module Admin
      class WorkspaceOverridesController < BaseController
        before_action :require_superadmin!
        skip_before_action :set_current_workspace

        # POST /api/v1/admin/feature_flags/:feature_flag_id/workspace_overrides
        def create
          flag_name = params[:feature_flag_id]
          workspace = Workspace.find(params[:workspace_id])
          enabled = params.fetch(:enabled, true)

          override = FeatureFlagOverride.find_or_initialize_by(
            flag_name: flag_name,
            workspace_id: workspace.id
          )
          override.enabled = enabled
          override.save!

          AdminAuditLog.create!(
            admin: current_user,
            action: "create_workspace_override",
            resource_type: "FeatureFlag",
            resource_id: flag_name,
            metadata: { workspace_id: workspace.id, workspace_name: workspace.name, enabled: enabled }
          )

          render json: {
            message: "Override created for #{workspace.name}.",
            data: {
              id: override.id,
              flag_name: flag_name,
              workspace_id: workspace.id,
              workspace_name: workspace.name,
              enabled: override.enabled
            }
          }, status: :created
        end

        # DELETE /api/v1/admin/feature_flags/:feature_flag_id/workspace_overrides/:id
        def destroy
          flag_name = params[:feature_flag_id]
          override = FeatureFlagOverride.find_by!(
            flag_name: flag_name,
            workspace_id: params[:id]
          )

          workspace_name = override.workspace&.name
          override.destroy!

          AdminAuditLog.create!(
            admin: current_user,
            action: "destroy_workspace_override",
            resource_type: "FeatureFlag",
            resource_id: flag_name,
            metadata: { workspace_id: params[:id], workspace_name: workspace_name }
          )

          render json: { message: "Override removed." }, status: :ok
        end
      end
    end
  end
end

