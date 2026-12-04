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
      before_action :set_since, only: %i[index stats]

      # Skip policy_scope - visitor sessions use custom scoping via require_pixel_tracking!
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/visitor_sessions
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        sessions = sessions_in_period.recent
        sessions = sessions.enriched if params[:enriched] == "true"
        sessions = sessions.unenriched if params[:enriched] == "false"
        sessions = sessions.by_company(params[:company]) if params[:company].present?
        sessions = sessions.by_source(params[:source]) if params[:source].present?
        sessions = sessions.matching(search_term) if search_term.present?

        pagy_obj, records = pagy(sessions, limit: page_size)
        render json: {
          data: serialize_sessions(records),
          meta: pagination_meta(pagy_obj)
        }
      end

      # GET /api/v1/workspaces/:workspace_id/visitor_sessions/:id
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        render_resource(@visitor_session, VisitorSessionSerializer, params: { include_recent_page_views: true })
      end

      # GET /api/v1/workspaces/:workspace_id/visitor_sessions/stats
      # The web app reads these keys from the top level of the body (VisitorStats).
      def stats
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        sessions = sessions_in_period
        render json: {
          total_visitors: sessions.count,
          social_visitors: sessions.from_social.count,
          enriched_count: sessions.enriched.count,
          by_source: sessions.where.not(referrer_source: nil).group(:referrer_source).count
        }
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

      # `since` is optional; without it the list and stats cover all time.
      def set_since
        return if params[:since].blank?

        @since = parse_since(params[:since])
        render_bad_request("since must be an ISO 8601 date (YYYY-MM-DD) or date and time.") unless @since
      end

      # Returns nil for anything unreadable. A date alone means midnight UTC.
      def parse_since(value)
        # The four-digit year keeps the value inside what the database can compare.
        return unless value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}(T|\z)/)

        # Time.zone.iso8601 alone would roll 30 February over into March.
        Date.iso8601(value)
        Time.zone.iso8601(value)
      rescue ArgumentError
        nil
      end

      def sessions_in_period
        sessions = current_workspace.visitor_sessions
        @since ? sessions.seen_since(@since) : sessions
      end

      def search_term
        params[:search].to_s.strip
      end

      def page_size
        requested = params[:per_page].to_s.to_i
        requested.positive? ? [requested, Pagy::DEFAULT[:max_limit]].min : Pagy::DEFAULT[:limit]
      end

      def serialize_sessions(records)
        VisitorSessionSerializer.new(records).serializable_hash[:data]
      end
    end
  end
end
