# frozen_string_literal: true

module Linkedin
  class OrganizationService
    # REST API endpoints — both are available under /rest/ and work with
    # the LinkedIn-Version header that ApiClient sends on every request.
    ORGANIZATION_ACLS_ENDPOINT = "/rest/organizationAcls"
    ORGANIZATIONS_ENDPOINT = "/rest/organizations"

    def initialize(integration)
      @client = ApiClient.new(integration)
      @integration = integration
    end

    def fetch_organizations
      acls = fetch_organization_acls
      org_ids = acls.map { |acl| extract_org_id(acl) }.compact
      return [] if org_ids.empty?

      # Batch GET — one request for all orgs, avoids per-org rate limit hits
      fetch_organizations_batch(org_ids)
    end

    def fetch_organization_details(org_id)
      results = fetch_organizations_batch([org_id])
      results.first
    rescue StandardError
      nil
    end

    private

    def fetch_organization_acls
      data = @client.get(ORGANIZATION_ACLS_ENDPOINT, params: {
                           q: "roleAssignee",
                           role: "ADMINISTRATOR",
                           state: "APPROVED"
                         })

      data["elements"] || []
    rescue Faraday::ClientError => e
      Rails.logger.error("[OrganizationService] Error fetching organization ACLs: #{e.class}: #{e.message}")
      []
    end

    def extract_org_id(acl)
      # Both v2 and REST return "organization" as a URN (e.g. "urn:li:organization:12345")
      org_urn = acl["organization"]
      return nil unless org_urn

      org_urn.split(":").last
    end

    def fetch_organizations_batch(org_ids)
      # REST batch GET: GET /rest/organizations?ids=List(id1,id2,...)
      # https://learn.microsoft.com/en-us/linkedin/marketing/community-management/organizations/organization-lookup-api
      # Requires X-Restli-Protocol-Version: 2.0.0 header (already set by ApiClient).
      # The parentheses and commas are Rest.li syntax, so they are sent unescaped.
      # Returns { "results": { "id1": { org data }, ... }, "errors": { ... }, "statuses": { ... } }
      ids_param = "List(#{org_ids.map { |org_id| ERB::Util.url_encode(org_id) }.join(",")})"
      data = @client.get(ORGANIZATIONS_ENDPOINT, params: { ids: ids_param }, restli: true)

      log_batch_errors(data["errors"])
      results = data["results"] || {}
      org_ids.filter_map do |org_id|
        org_data = results[org_id]
        next nil unless org_data.is_a?(Hash)

        {
          id: org_id.to_s,
          name: org_data["localizedName"] || org_data.dig("name", "localized")&.values&.first,
          description: org_data["localizedDescription"] || org_data.dig("description", "localized")&.values&.first,
          vanity_name: org_data["vanityName"],
          logo_url: extract_logo_url(org_data),
          organization_type: org_data["organizationType"]
        }
      end
    rescue Faraday::ClientError => e
      Rails.logger.error("[OrganizationService] Batch fetch failed (#{e.class}: #{e.message}), falling back to individual lookups")
      fetch_organizations_individually(org_ids)
    rescue StandardError => e
      Rails.logger.error("[OrganizationService] Unexpected error in batch fetch: #{e.class}: #{e.message}")
      []
    end

    # A batch answers 200 even when it refuses some of its pages.
    def log_batch_errors(errors)
      errors.to_h.each do |org_id, error|
        Rails.logger.error("[OrganizationService] Error fetching org #{org_id}: #{error["status"]} #{error["message"]}")
      end
    end

    def fetch_organizations_individually(org_ids)
      org_ids.filter_map do |org_id|
        data = @client.get("#{ORGANIZATIONS_ENDPOINT}/#{org_id}")
        {
          id: org_id.to_s,
          name: data["localizedName"] || data.dig("name", "localized")&.values&.first,
          description: data["localizedDescription"] || data.dig("description", "localized")&.values&.first,
          vanity_name: data["vanityName"],
          logo_url: extract_logo_url(data),
          organization_type: data["organizationType"]
        }
      rescue StandardError => e
        Rails.logger.error("[OrganizationService] Error fetching org #{org_id}: #{e.class}: #{e.message}")
        nil
      end
    end

    def extract_logo_url(data)
      # REST API returns logoV2 with a different structure
      data.dig("logoV2", "original~", "elements", 0, "identifiers", 0, "identifier") ||
        data.dig("logoV2", "cropped~", "elements", 0, "identifiers", 0, "identifier")
    end
  end
end
