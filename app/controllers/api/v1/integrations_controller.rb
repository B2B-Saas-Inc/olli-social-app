# frozen_string_literal: true
module Api
module V1
class IntegrationsController < BaseController
  # GET /api/v1/workspaces/:workspace_id/integrations
  def index
    integrations = current_workspace.integrations.active_integrations

    render json: {
      data: IntegrationSerializer.new(integrations).serializable_hash[:data] || [],
      meta: { count: integrations.size }
    }, status: :ok
  end
end
end
end
