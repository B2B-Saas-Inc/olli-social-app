# frozen_string_literal: true
module Api
  module V1
    class VisitorSessionsController < BaseController
      include Pagy::Backend

      before_action :set_current_workspace
      before_action :require_pixel_tracking!
      before_action :set_visitor_session, only: [:show, :enrich]

      # GET /api/v1/workspaces/:workspace_id/visitor_sessions
      def index
        sessions = current_workspace.visitor_sessions.recent

        # Filters
        if params[:enriched] == "true"
          sessions = sessions.enriched
        elsif params[:enriched] == "false"
          sessions = sessions.unenriched
        end

        if params[:company].present?
          sessions = sessions.by_company(params[:company])
        end

        if params[:source].present?
          sessions = sessions.by_source(params[:source])
        end

        if params[:search].present?
          search_term = "%#{ActiveRecord::Base.sanitize_sql_like(params[:search])}%"
          sessions = sessions.where(
            "email ILIKE :q OR company ILIKE :q OR visitor_id ILIKE :q",
            q: search_term
          )
        end

        pagy, records = pagy(sessions, items: params.fetch(:per_page, 25).to_i)

        render json: VisitorSessionSerializer.new(
          records,
          meta: {
            page: pagy.page,
            per_page: pagy.items,
            total_count: pagy.count,
            total_pages: pagy.pages
          }
        ).serializable_hash
      end

      # GET /api/v1/workspaces/:workspace_id/visitor_sessions/:id
      def show
        page_views = PageView.where(
          workspace: current_workspace,
          visitor_id: @visitor_session.visitor_id
        ).recent.limit(50)

        session_data = VisitorSessionSerializer.new(@visitor_session).serializable_hash
        session_data[:data][:attributes][:recent_page_views] = page_views.map do |pv|
          {
            url: pv.url,
            referrer: pv.referrer,
            referrer_source: pv.referrer_source,
            user_agent: pv.user_agent,
            visited_at: pv.created_at.iso8601
          }
        end

        render json: session_data
      end

      # GET /api/v1/workspaces/:workspace_id/visitor_sessions/stats
      def stats
        base = current_workspace.visitor_sessions

        render json: {
          total_visitors: base.count,
          social_visitors: base.from_social.count,
          enriched_count: base.enriched.count,
          by_source: base.group(:referrer_source).count
        }
      end

      # POST /api/v1/workspaces/:workspace_id/visitor_sessions/:id/enrich
      def enrich
        if @visitor_session.enriched?
          render json: {
            error: { code: "already_enriched", message: "This visitor has already been enriched" }
          }, status: :unprocessable_entity
          return
        end

        EnrichVisitorJob.perform_later(@visitor_session.id)

        render json: { status: "enqueued", message: "Enrichment job has been queued" }
      end

      private

      def set_visitor_session
        @visitor_session = current_workspace.visitor_sessions.find(params[:id])
      end
    end
  end
end
