# frozen_string_literal: true

module Api
  module V1
    module Admin
      # The kill switch for short links that are being abused: one link by its
      # URL, or every link of a workspace. A disabled link answers 410.
      class ShortLinksController < BaseController
        # POST /api/v1/admin/short_links/disable { url: "https://olli.link/abc1234", reason: }
        # or { workspace_id:, reason: } for all of a workspace's links.
        def disable
          reason = params[:reason].to_s.strip
          return render_error("Give a reason") if reason.empty?

          links = links_to_disable
          return if performed?

          count = links.enabled.update_all(disabled_at: Time.current, disabled_reason: reason.first(200), updated_at: Time.current)
          ShortLinkRedirectsController.forget_all
          render json: { data: { disabled: count } }
        end

        private

        def links_to_disable
          if params[:workspace_id].present?
            Workspace.find(params[:workspace_id]).short_links
          else
            uri = URI.parse(params[:url].to_s)
            code = uri.path.to_s.delete_prefix("/")
            link = ShortLink.where(host: uri.host.to_s.downcase, code: code)
            render_error("No short link at that address", status: :not_found) unless link.exists?
            link
          end
        rescue URI::InvalidURIError
          render_error("Send the short link's full address")
        end
      end
    end
  end
end
