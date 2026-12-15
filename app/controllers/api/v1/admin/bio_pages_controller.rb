# frozen_string_literal: true

module Api
  module V1
    module Admin
      # Support's tools for Link in bio pages: turn one off, give it back, move a
      # handle after a dispute, and read what people reported.
      class BioPagesController < BaseController
        before_action :set_page, only: %i[disable enable handle]

        # GET /api/v1/admin/bio_pages/reports
        def reports
          rows = BioPageReport.unresolved.includes(:bio_page).order(created_at: :desc).limit(200)
          render json: { data: rows.map do |report|
            { id: report.id, reason: report.reason, details: report.details, created_at: report.created_at,
              page: { id: report.bio_page_id, handle: report.bio_page.handle, status: report.bio_page.status } }
          end }
        end

        # POST /api/v1/admin/bio_pages/:id/disable { reason: }
        def disable
          reason = params[:reason].to_s.strip
          return render_error("Give a reason") if reason.empty?

          @page.disable!(reason)
          @page.short_links_for_items.update_all(disabled_at: Time.current, disabled_reason: "page_disabled", updated_at: Time.current)
          BioPageReport.where(bio_page_id: @page.id).unresolved.update_all(resolved_at: Time.current)
          audit("disable_bio_page", reason: reason)
          forget_caches
          render json: { data: { id: @page.id, status: @page.status } }
        end

        # POST /api/v1/admin/bio_pages/:id/enable
        def enable
          @page.enable!
          @page.short_links_for_items.where(disabled_reason: "page_disabled").update_all(disabled_at: nil, disabled_reason: nil,
                                                                                         updated_at: Time.current)
          audit("enable_bio_page")
          forget_caches
          render json: { data: { id: @page.id, status: @page.status } }
        end

        # PATCH /api/v1/admin/bio_pages/:id/handle { handle:, reason: }
        def handle
          reason = params[:reason].to_s.strip
          return render_error("Give a reason") if reason.empty?

          before = @page.handle
          @page.handle = params[:handle]
          @page.save!
          audit("reassign_bio_handle", from: before, to: @page.handle, reason: reason)
          forget_caches
          render json: { data: { id: @page.id, handle: @page.handle } }
        end

        private

        def set_page
          @page = BioPage.find(params[:id])
        end

        def audit(action, **metadata)
          AdminAuditLog.create!(admin: current_user, action: action, resource_type: "BioPage", resource_id: @page.id, metadata: metadata)
        end

        def forget_caches
          PublicBioPagesController.forget_all
          ShortLinkRedirectsController.forget_all
          ::BioPages::Hosts.reset!
        end
      end
    end
  end
end
