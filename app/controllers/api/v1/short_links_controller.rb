# frozen_string_literal: true

module Api
  module V1
    # Clicks on the workspace's short links. Every member can read them, as they
    # can read the posts the links are in. Short links are on every plan; only
    # links on an own domain need the Team plan, and that is checked where the
    # domain is chosen.
    class ShortLinksController < BaseController
      # The list comes through current_workspace, not a policy scope.
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/short_links
      # Optional: since (YYYY-MM-DD or ISO 8601), calendar_event_id, network, limit (max 200).
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        since = nil
        if params[:since].present?
          since = VisitorSession.parse_since(params[:since].to_s)
          return render_error("since must be a date such as 2026-12-01.", code: "invalid_since") unless since
        end

        stats = ::ShortLinks::Stats.new(current_workspace, since: since, calendar_event_id: params[:calendar_event_id],
                                                           network: params[:network], limit: params.fetch(:limit, 50))
        render json: { data: stats.as_json }
      end
    end
  end
end
