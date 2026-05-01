# frozen_string_literal: true

# Controller: VisitorSessionsController
# Manages prospecting pixel visitor sessions.
# Authorized via workspace membership.
module Api
  module V1
    class VisitorSessionsController < BaseController
      include Pagy::Backend

      before_action :set_current_workspace
      before_action :require_pixel_tracking!
      before_action :set_visitor_session, only: %i[show enrich]

      # Skip policy_scope - visitor sessions use custom scoping via require_pixel_tracking!
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/visitor_sessions
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        sessions = current_workspace.visitor_sessions.recent
        sessions = sessions.enriched if params[:enriched] == "true"
        sessions = sessions.unenriched if params[:enriched] == "false"
        sessions = sessions.by_company(params[:company]) if params[:company].present?
        sessions = sessions.by_source(params[:source]) if params[:source].present?

        pagy_obj, records = pagy(sessions)
        render json: {
          data: records.map { |s| serialize_session(s) },
          meta: pagination_meta(pagy_obj)
        }
      end

      # GET /api/v1/workspaces/:workspace_id/visitor_sessions/:id
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        render json: { data: serialize_session(@visitor_session) }
      end

      # GET /api/v1/workspaces/:workspace_id/visitor_sessions/stats
      def stats
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        render json: { data: { total: current_workspace.visitor_sessions.count } }
      end

      # POST /api/v1/workspaces/:workspace_id/visitor_sessions/:id/enrich
      def enrich
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        EnrichVisitorJob.perform_later(@visitor_session.id)
        render json: { message: "Enrichment queued." }
      end

      private

      def set_visitor_session
        @visitor_session = current_workspace.visitor_sessions.find(params[:id])
      end

      def serialize_session(session)
        { id: session.id, type: "visitor_session",
          attributes: { ip: session.ip_address, user_agent: session.user_agent,
                        source: session.source, enriched: session.enriched?,
                        company: session.company_name, created_at: session.created_at } }
      end
    end
  end
end
