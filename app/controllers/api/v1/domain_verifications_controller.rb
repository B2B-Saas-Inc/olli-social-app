# frozen_string_literal: true

module Api
  module V1
    class DomainVerificationsController < BaseController
      # GET /api/v1/workspaces/:workspace_id/domain_verification
      # Returns the current verification record (token + status).
      def show
        authorize current_workspace, :update?
        record = find_or_build_record
        render json: serialize_record(record), status: :ok
      end

      # POST /api/v1/workspaces/:workspace_id/domain_verification
      # Ensures a verification record exists and returns it.
      def create
        authorize current_workspace, :update?

        unless current_workspace.domain.present?
          return render_error("Set a domain before initiating verification.", status: :unprocessable_entity)
        end

        record = current_workspace.domain_verification ||
                 current_workspace.build_domain_verification(domain: current_workspace.domain)

        # If the domain changed since last verification attempt, reset
        if record.domain != current_workspace.domain
          record.assign_attributes(domain: current_workspace.domain, verified_at: nil)
          record.verification_token = nil # triggers regeneration via callback
        end

        record.save!
        render json: serialize_record(record), status: :ok
      end

      # POST /api/v1/workspaces/:workspace_id/domain_verification/verify
      # Checks DNS TXT records for the verification token.
      def verify
        authorize current_workspace, :update?

        record = current_workspace.domain_verification
        unless record
          return render_error("Initiate verification first.", status: :unprocessable_entity)
        end

        if record.verified?
          return render json: serialize_record(record).merge(message: "Domain already verified."), status: :ok
        end

        if dns_verified?(record.domain, record.verification_token)
          record.verify!
          render json: serialize_record(record).merge(message: "Domain verified successfully!"), status: :ok
        else
          render json: serialize_record(record).merge(
            verified: false,
            message: "TXT record not found. DNS changes can take up to 48 hours to propagate."
          ), status: :ok
        end
      end

      private

      def find_or_build_record
        current_workspace.domain_verification
      end

      def serialize_record(record)
        return { verified: false, token: nil } unless record

        {
          verified: record.verified?,
          token: record.verification_token,
          domain: record.domain,
          verified_at: record.verified_at,
        }
      end

      # Uses Ruby's stdlib Resolv to check DNS TXT records for the token.
      def dns_verified?(domain, token)
        require "resolv"
        resolver = Resolv::DNS.new
        txt_records = resolver.getresources(domain, Resolv::DNS::Resource::IN::TXT)
        txt_records.any? { |r| r.strings.join.include?(token) }
      rescue Resolv::ResolvError, Resolv::ResolvTimeout => e
        Rails.logger.warn("[DomainVerification] DNS lookup failed for #{domain}: #{e.message}")
        false
      ensure
        resolver&.close
      end
    end
  end
end
