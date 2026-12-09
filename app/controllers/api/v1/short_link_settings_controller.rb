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
        settings = current_workspace.settings.to_h.deep_dup
        short_links = settings["short_links"].is_a?(Hash) ? settings["short_links"] : {}

        short_links["shorten_by_default"] = ActiveModel::Type::Boolean.new.cast(given[:shorten_by_default]) if given.key?(:shorten_by_default)
        if given.key?(:domain_id)
          return plan_required if given[:domain_id].present? && !::ShortLinks::DomainAccess.allowed?(current_workspace)

          problem = domain_problem(given[:domain_id].presence)
          return render_error(problem) if problem

          short_links["domain_id"] = given[:domain_id].presence
        end
        if given.key?(:utm)
          utm = given[:utm].respond_to?(:to_unsafe_h) ? given[:utm].to_unsafe_h : given[:utm]
          problems = ::ShortLinks::Utm.errors(utm)
          return render_error(problems.first, details: problems) if problems.any?

          settings["utm"] = ::ShortLinks::Utm.normalize(::ShortLinks::Utm.normalize(settings["utm"]).merge(utm.transform_values do |own|
            { "value" => own["value"].to_s, "override" => ActiveModel::Type::Boolean.new.cast(own["override"]) == true }
          end))
        end

        settings["short_links"] = short_links
        current_workspace.update!(settings: settings)
        render json: { data: ::ShortLinks::Settings.new(current_workspace).as_json }
      end

      private

      def domain_problem(id)
        return if id.nil?

        "That domain isn't ready yet." unless current_workspace.short_link_domains.status_active.exists?(id: id)
      end

      def plan_required
        render json: { error: { code: "plan_limit", message: ::ShortLinks::DomainAccess::MESSAGE,
                                details: { feature: "branded_short_links", upgrade_url: "/billing" } } }, status: :payment_required
      end
    end
  end
end
