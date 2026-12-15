# frozen_string_literal: true

module Api
  module V1
    # A workspace's own domains (Team and Custom plans), for short links or for its
    # Link in bio page. Each purpose has its own list. Admins only.
    class ShortLinkDomainsController < BaseController
      MAX_DOMAINS = 5

      before_action :authorize_admin
      # The list comes through current_workspace, not a policy scope.
      skip_after_action :verify_policy_scoped, only: :index
      before_action :set_domain, only: %i[check destroy]

      # GET /api/v1/workspaces/:workspace_id/short_link_domains?purpose=short_links|bio_page
      def index
        domains = current_workspace.short_link_domains.where(purpose: purpose).where.not(status: "retired").order(:created_at)
        render json: { data: domains.map { |domain| serialize(domain) } }
      end

      # POST /api/v1/workspaces/:workspace_id/short_link_domains { hostname:, purpose: }
      def create
        return plan_required(purpose) unless ::ShortLinks::DomainAccess.allowed?(current_workspace)
        if current_workspace.short_link_domains.where(purpose: purpose).where.not(status: "retired").count >= MAX_DOMAINS
          return render_error("A workspace can have #{MAX_DOMAINS} #{purpose == "bio_page" ? "Link in bio" : "short-link"} domains.")
        end

        domain = current_workspace.short_link_domains.new(hostname: params[:hostname], purpose: purpose)
        return render_error(domain.errors.full_messages.first, details: domain.errors.full_messages) unless domain.save

        render json: { data: serialize(domain) }, status: :created
      end

      # POST /api/v1/workspaces/:workspace_id/short_link_domains/:id/check
      def check
        return plan_required(@domain.purpose) unless ::ShortLinks::DomainAccess.allowed?(current_workspace)

        ::ShortLinks::DomainCheck.new(@domain).call unless @domain.status_active?
        render json: { data: serialize(@domain) }
      end

      # DELETE /api/v1/workspaces/:workspace_id/short_link_domains/:id
      # A domain that posts link to keeps serving those links and gets no new
      # ones. One with no links is deleted, with its certificate.
      def destroy
        settings = current_workspace.settings.to_h.deep_dup
        if settings.dig("short_links", "domain_id") == @domain.id
          settings["short_links"]["domain_id"] = nil
          current_workspace.update!(settings: settings)
        end

        if @domain.short_links.exists?
          @domain.update!(status: :retired)
        else
          remove_certificate(@domain.hostname)
          @domain.destroy!
        end
        ::ShortLinks::Hosts.reset!
        head :no_content
      end

      private

      def authorize_admin
        authorize current_workspace, :update?
      end

      def set_domain
        @domain = current_workspace.short_link_domains.where.not(status: "retired").find(params[:id])
      end

      def purpose
        ShortLinkDomain.purposes.key?(params[:purpose].to_s) ? params[:purpose].to_s : "short_links"
      end

      def plan_required(domain_purpose)
        message = domain_purpose == "bio_page" ? ::BioPages::Access::DOMAIN_MESSAGE : ::ShortLinks::DomainAccess::MESSAGE
        render json: { error: { code: "plan_limit", message: message,
                                details: { feature: "branded_short_links", upgrade_url: "/billing" } } }, status: :payment_required
      end

      def remove_certificate(hostname)
        ::Fly::Certificates.new.remove(hostname) if ::Fly::Certificates.configured?
      rescue Faraday::Error => e
        Rails.logger.warn("[ShortLinkDomains] Could not remove the certificate for #{hostname}: #{e.class}")
      end

      def serialize(domain)
        {
          id: domain.id, hostname: domain.hostname, purpose: domain.purpose, status: domain.status, records: domain.dns_records,
          verified_at: domain.verified_at, certificate_issued_at: domain.certificate_issued_at,
          last_checked_at: domain.last_checked_at, last_error: domain.last_error, created_at: domain.created_at
        }
      end
    end
  end
end
