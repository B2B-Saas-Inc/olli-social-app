# frozen_string_literal: true

module Api
  module V1
    # The workspace's short-link and UTM settings. Every member reads them, since
    # Compose shows what each link will become; only admins change them.
    class ShortLinkSettingsController < BaseController
      # GET /api/v1/workspaces/:workspace_id/short_link_settings
      def show
        authorize current_workspace, :show?
        render json: { data: ::ShortLinks::Settings.new(current_workspace).as_json }
      end

      # PATCH /api/v1/workspaces/:workspace_id/short_link_settings
      # Takes any of shorten_by_default, domain_id (null for Olli's domain) and
      # utm: { <parameter>: { value:, override: } }.
      def update
        authorize current_workspace, :update?
        given = params.require(:short_link_settings)
        result = ::ShortLinks::SettingsUpdate.new(current_workspace)
                                             .call(given.respond_to?(:to_unsafe_h) ? given.to_unsafe_h : given)

        case result.status
        when :ok then render json: { data: ::ShortLinks::Settings.new(current_workspace).as_json }
        when :plan_required then plan_required
        else render_error(result.message, details: result.details)
        end
      end

      private

      def plan_required
        render json: { error: { code: "plan_limit", message: ::ShortLinks::DomainAccess::MESSAGE,
                                details: { feature: "branded_short_links", upgrade_url: "/billing" } } }, status: :payment_required
      end
    end
  end
end
