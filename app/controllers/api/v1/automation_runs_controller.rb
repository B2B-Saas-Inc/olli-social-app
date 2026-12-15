# frozen_string_literal: true

# An automation's runs, newest first (spec 7.2, 12.2). Paginated.
module Api
  module V1
    class AutomationRunsController < BaseController
      require_module :automations

      skip_after_action :verify_policy_scoped

      # GET /v1/workspaces/:workspace_id/automations/:automation_id/runs
      def index
        automation = current_workspace.automations.find(params[:automation_id])
        authorize automation, :runs?
        runs = automation.runs.includes(:studio_render).newest_first
        runs = runs.real if params[:test].to_s == "false"
        render_paginated(runs, AutomationRunSerializer)
      end
    end
  end
end
